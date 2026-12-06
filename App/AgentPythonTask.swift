import Foundation

/// Compile or run an existing reviewed Python file, without model-generated wrapper code.
enum AgentPythonTask {
    static func wrapper(source: String, file: URL, kind: AgentTasks.Kind) throws -> String {
        guard (kind == .checkPython || kind == .runPython), source.utf8.count <= 65536,
              !source.contains("\0"), file.isFileURL, file.pathExtension.lowercased() == "py" else { throw AgentTasks.Failure.invalid }
        let code = Data(source.utf8).base64EncodedString()
        let path = Data(file.path.utf8).base64EncodedString()
        let setup = """
        import base64 as _pd_b64
        _pd_filename = _pd_b64.b64decode('\(path)').decode('utf-8')
        _pd_code = compile(_pd_b64.b64decode('\(code)').decode('utf-8'), _pd_filename, 'exec')
        """
        if kind == .checkPython { return setup + "\nprint('Python syntax accepted (not executed).')\n" }
        return setup + "\n" + """
        import sys as _pd_sys
        import os as _pd_os
        import io as _pd_io
        _pd_old_stdin = _pd_sys.stdin
        _pd_old_path = _pd_sys.path[:]
        _pd_old_argv = _pd_sys.argv[:]
        try:
            _pd_sys.path.insert(0, _pd_os.path.dirname(_pd_filename))
            _pd_sys.argv = [_pd_filename]
            _pd_sys.stdin = _pd_io.StringIO('')
            _pd_namespace = {'__name__': '__main__', '__file__': _pd_filename, '__package__': None}
            try:
                exec(_pd_code, _pd_namespace)
            except SystemExit as _pd_exit:
                if _pd_exit.code is not None and _pd_exit.code != 0:
                    raise
        finally:
            _pd_sys.path[:] = _pd_old_path
            _pd_sys.argv[:] = _pd_old_argv
            _pd_sys.stdin = _pd_old_stdin
        """ + "\n"
    }
}
