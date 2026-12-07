#import "PDPython.h"
#include <Python/Python.h>
#include <stdatomic.h>

static atomic_bool stopRequested = false;
static NSCondition *consoleLock;
static NSMutableString *consoleOutput;
static NSString *consoleInput;
static BOOL waitingForInput;
static BOOL inputEOF;
static BOOL outputTruncated;
static void PDInitConsole(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        consoleLock = [NSCondition new];
        consoleOutput = [NSMutableString new];
    });
}
void PDResetPythonConsole(void) {
    PDInitConsole(); [consoleLock lock];
    [consoleOutput setString:@""]; consoleInput = nil;
    inputEOF = NO; outputTruncated = NO; waitingForInput = NO;
    atomic_store(&stopRequested, false);
    [consoleLock unlock];
}
BOOL PDSubmitPythonEOF(void) {
    PDInitConsole(); [consoleLock lock];
    BOOL accepted = waitingForInput && !consoleInput && !inputEOF;
    if (accepted) { inputEOF = YES; [consoleLock broadcast]; }
    [consoleLock unlock]; return accepted;
}
void PDRequestPythonStop(void) {
    PDInitConsole();
    [consoleLock lock];
    atomic_store(&stopRequested, true);
    [consoleLock broadcast];
    [consoleLock unlock];
}
BOOL PDPythonWaitingForInput(void) {
    PDInitConsole(); [consoleLock lock];
    BOOL value = waitingForInput && !consoleInput;
    [consoleLock unlock]; return value;
}
BOOL PDSubmitPythonInput(NSString *line) {
    PDInitConsole(); [consoleLock lock];
    BOOL accepted = waitingForInput && !consoleInput && line.length <= 8192;
    if (accepted) { consoleInput = [line stringByAppendingString:@"\n"]; [consoleLock signal]; }
    [consoleLock unlock]; return accepted;
}
NSString *PDDrainPythonOutput(void) {
    PDInitConsole(); [consoleLock lock];
    NSString *value = [consoleOutput copy]; [consoleOutput setString:@""];
    if (outputTruncated) { value = [value stringByAppendingString:@"\n[output buffer truncated]\n"]; outputTruncated = NO; }
    [consoleLock unlock]; return value;
}
static PyObject *PDWrite(PyObject *self, PyObject *arg) {
    Py_ssize_t size;
    const char *bytes = PyUnicode_AsUTF8AndSize(arg, &size);
    if (!bytes) return NULL;
    @autoreleasepool {
        NSString *value = [[NSString alloc] initWithBytes:bytes length:size encoding:NSUTF8StringEncoding];
        PDInitConsole(); [consoleLock lock];
        if (value) {
            NSUInteger keep = MIN(value.length, 65536 - consoleOutput.length);
            if (keep < value.length && keep > 0 && CFStringIsSurrogateHighCharacter([value characterAtIndex:keep - 1])) keep--;
            if (keep) [consoleOutput appendString:[value substringToIndex:keep]];
            if (keep < value.length) outputTruncated = YES;
        }
        [consoleLock unlock];
    }
    Py_RETURN_NONE;
}
static PyObject *PDRead(PyObject *self, PyObject *unused) {
    PDInitConsole();
    NSString *line = nil;
    BOOL stopped;
    Py_BEGIN_ALLOW_THREADS
    [consoleLock lock]; waitingForInput = YES;
    while (!consoleInput && !inputEOF && !atomic_load(&stopRequested)) [consoleLock wait];
    stopped = atomic_load(&stopRequested);
    line = consoleInput ?: @""; consoleInput = nil; waitingForInput = NO;
    [consoleLock unlock];
    Py_END_ALLOW_THREADS
    if (stopped) { atomic_store(&stopRequested, false); PyErr_SetNone(PyExc_KeyboardInterrupt); return NULL; }
    NSData *data = [line dataUsingEncoding:NSUTF8StringEncoding];
    return PyUnicode_DecodeUTF8(data.bytes, data.length, "strict");
}
static PyMethodDef writeMethod = {"_pd_write", PDWrite, METH_O, NULL};
static PyMethodDef readMethod = {"_pd_read", PDRead, METH_NOARGS, NULL};
static int PDTrace(PyObject *obj, PyFrameObject *frame, int event, PyObject *arg) {
    if (atomic_exchange(&stopRequested, false)) {
        PyErr_SetNone(PyExc_KeyboardInterrupt);
        return -1;
    }
    return 0;
}

// Call on a single dedicated interpreter thread. Not yet linked.
static PyObject *replNamespace;
// Both entry points share the same dedicated Python worker and interpreter initialization.
static NSString *PDEnsurePython(NSURL *library) {
    if (!Py_IsInitialized()) {
        PyPreConfig preconfig;
        PyPreConfig_InitIsolatedConfig(&preconfig);
        preconfig.utf8_mode = 1;
        PyStatus prestatus = Py_PreInitialize(&preconfig);
        if (PyStatus_Exception(prestatus)) return @"Python preinitialization failed.";
        PyConfig config;
        PyConfig_InitIsolatedConfig(&config);
        config.install_signal_handlers = 0;
        config.buffered_stdio = 0;
        config.write_bytecode = 0;
        config.site_import = 0;
        config.module_search_paths_set = 1;
        wchar_t *path = Py_DecodeLocale(library.path.fileSystemRepresentation, NULL);
        if (!path) { PyConfig_Clear(&config); return @"Invalid Python library path."; }
        PyStatus result = PyWideStringList_Append(&config.module_search_paths, path);
        PyMem_RawFree(path);
        if (!PyStatus_Exception(result)) {
            NSString *extensions = [library.path stringByAppendingPathComponent:@"lib-dynload"];
            wchar_t *extensionPath = Py_DecodeLocale(extensions.fileSystemRepresentation, NULL);
            if (extensionPath) {
                result = PyWideStringList_Append(&config.module_search_paths, extensionPath);
                PyMem_RawFree(extensionPath);
            }
        }
        // LiveContainer's process executable is not the guest bundle executable.
        // CPython's AppleFrameworkLoader resolves .fwork paths from sys.executable.
        NSString *bundleRoot = library.URLByDeletingLastPathComponent.path;
        NSString *guestExecutable = [bundleRoot stringByAppendingPathComponent:@"PocketDev"];
        if (!PyStatus_Exception(result)) result = PyConfig_SetBytesString(&config, &config.executable, guestExecutable.fileSystemRepresentation);
        if (!PyStatus_Exception(result)) result = PyConfig_SetBytesString(&config, &config.base_executable, guestExecutable.fileSystemRepresentation);
        if (!PyStatus_Exception(result)) result = Py_InitializeFromConfig(&config);
        NSString *error = PyStatus_Exception(result) ? [NSString stringWithUTF8String:result.err_msg ?: "Python initialization failed"] : nil;
        PyConfig_Clear(&config);
        if (error) return error;
        PyEval_SaveThread();
    }
    return nil;
}

NSString *PDCheckPythonSyntax(NSString *source, NSURL *library) {
    if ([source lengthOfBytesUsingEncoding:NSUTF8StringEncoding] > 65536 ||
        [source rangeOfString:[NSString stringWithFormat:@"%C", (unichar)0]].location != NSNotFound) {
        return @"Unsupported Python source size or encoding.";
    }
    NSString *failure = PDEnsurePython(library);
    if (failure) return failure;
    PyGILState_STATE gil = PyGILState_Ensure();
    PyCompilerFlags flags = { .cf_flags = PyCF_IGNORE_COOKIE, .cf_feature_version = PY_MINOR_VERSION };
    PyObject *code = Py_CompileStringExFlags(source.UTF8String, "<proposed edit>", Py_file_input, &flags, -1);
    NSString *diagnostic = nil;
    if (code) {
        Py_DECREF(code);
    } else {
        PyObject *error = PyErr_GetRaisedException();
        PyObject *line = error ? PyObject_GetAttrString(error, "lineno") : NULL;
        long number = line && PyLong_Check(line) ? PyLong_AsLong(line) : 0;
        diagnostic = number > 0 ? [NSString stringWithFormat:@"Python syntax rejected at line %ld.", number] :
            @"Python syntax rejected.";
        Py_XDECREF(line);
        Py_XDECREF(error);
        PyErr_Clear();
    }
    PyGILState_Release(gil);
    return diagnostic;
}

NSString *PDRunPython(NSString *source, NSURL *library, BOOL repl, BOOL reset, int *status) {
    *status = -1;
    NSString *initializationError = PDEnsurePython(library);
    if (initializationError) return initializationError;
    PyGILState_STATE gil = PyGILState_Ensure();
    // iOS path initialization may replace PyConfig.executable with "python3".
    // Set the actual guest executable before any extension imports.
    NSString *guestPath = [library.URLByDeletingLastPathComponent.path stringByAppendingPathComponent:@"PocketDev"];
    PyObject *guest = PyUnicode_DecodeFSDefault(guestPath.fileSystemRepresentation);
    if (!guest) { PyErr_Clear(); PyGILState_Release(gil); return @"Cannot encode guest executable path."; }
    int pathResult = PySys_SetObject("executable", guest);
    if (!pathResult) pathResult = PySys_SetObject("_base_executable", guest);
    Py_DECREF(guest);
    if (pathResult) { PyErr_Clear(); PyGILState_Release(gil); return @"Cannot configure guest executable path."; }
    PyObject *globals = PyDict_New();
    if (!globals) { PyErr_Clear(); PyGILState_Release(gil); return @"Cannot allocate Python namespace."; }
    PyObject *writer = PyCFunction_New(&writeMethod, NULL);
    PyObject *reader = PyCFunction_New(&readMethod, NULL);
    if (!writer || !reader) { Py_XDECREF(writer); Py_XDECREF(reader); Py_DECREF(globals); PyErr_Clear(); PyGILState_Release(gil); return @"Console initialization failed."; }
    PyDict_SetItemString(globals, "_pd_write", writer); Py_DECREF(writer);
    PyDict_SetItemString(globals, "_pd_read", reader); Py_DECREF(reader);
    const char *setup =
        "import sys, traceback, io\n"
        "class _Capture:\n"
        " def write(self, s): _pd_write(s); return len(s)\n"
        " def flush(self): pass\n"
        "class _LiveInput:\n"
        " def readline(self, size=-1): return _pd_read()\n"
        " def isatty(self): return False\n"
        "_capture=_Capture()\n";
    PyObject *prepared = PyRun_String(setup, Py_file_input, globals, globals);
    if (!prepared) { PyErr_Clear(); Py_DECREF(globals); PyGILState_Release(gil); return @"Python capture initialization failed."; }
    Py_DECREF(prepared);
    PyObject *capture = PyDict_GetItemString(globals, "_capture");
    PyObject *oldOut = PySys_GetObject("stdout"), *oldErr = PySys_GetObject("stderr");
    Py_XINCREF(oldOut); Py_XINCREF(oldErr); Py_INCREF(capture);
    PySys_SetObject("stdout", capture); PySys_SetObject("stderr", capture);
    PyObject *oldInput = PySys_GetObject("stdin");
    Py_XINCREF(oldInput);
    PyObject *emptyInput = PyRun_String("_LiveInput()", Py_eval_input, globals, globals);
    if (emptyInput) { PySys_SetObject("stdin", emptyInput); Py_DECREF(emptyInput); }
    else PyErr_Clear();
    if (repl && reset) Py_CLEAR(replNamespace);
    if (repl && !replNamespace) replNamespace = PyDict_New();
    PyObject *user = repl ? Py_XNewRef(replNamespace) : PyDict_New();
    if (user) {
        PyObject *name = PyUnicode_FromString("__main__");
        if (name) { PyDict_SetItemString(user, "__name__", name); Py_DECREF(name); }
    }
    PyEval_SetTrace(PDTrace, Py_None);
    PyObject *result = NULL;
    if (user) {
        if (repl) {
            PyObject *code = Py_CompileString(source.UTF8String, "<console>", Py_eval_input);
            if (code) {
                result = PyEval_EvalCode(code, user, user);
                Py_DECREF(code);
                if (result && result != Py_None) {
                    PyObject *hook = PySys_GetObject("displayhook");
                    PyObject *shown = hook ? PyObject_CallOneArg(hook, result) : NULL;
                    Py_DECREF(result);
                    result = shown;
                    if (!result && !PyErr_Occurred()) PyErr_SetString(PyExc_RuntimeError, "Missing displayhook");
                }
            } else if (PyErr_ExceptionMatches(PyExc_SyntaxError)) {
                PyErr_Clear();
                result = PyRun_String(source.UTF8String, Py_file_input, user, user);
            }
        } else result = PyRun_String(source.UTF8String, Py_file_input, user, user);
    }
    PyEval_SetTrace(NULL, NULL);
    atomic_store(&stopRequested, false);
    *status = result ? 0 : 1;
    if (!result) {
        // Fetch the exception instead of PyErr_PrintEx, which can exit on SystemExit.
        PyObject *exception = PyErr_GetRaisedException();
        if (exception) {
            PyDict_SetItemString(globals, "_exception", exception);
            Py_DECREF(exception);
            PyObject *printed = PyRun_String(
                "traceback.print_exception(_exception)", Py_file_input, globals, globals);
            Py_XDECREF(printed);
        }
        PyErr_Clear();
    }
    Py_XDECREF(result); Py_XDECREF(user);
    PySys_SetObject("stdin", oldInput); Py_XDECREF(oldInput);
    PySys_SetObject("stdout", oldOut); PySys_SetObject("stderr", oldErr);
    Py_XDECREF(oldOut); Py_XDECREF(oldErr);
    Py_DECREF(capture); Py_DECREF(globals); PyErr_Clear();
    PyGILState_Release(gil);
    return @"";
}
