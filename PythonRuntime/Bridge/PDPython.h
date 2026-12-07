#import <Foundation/Foundation.h>
NS_ASSUME_NONNULL_BEGIN
NSString * _Nullable PDCheckPythonSyntax(NSString *source, NSURL *library);
NSString *PDRunPython(NSString *source, NSURL *library, BOOL repl, BOOL reset, int *status);
void PDRequestPythonStop(void);
BOOL PDSubmitPythonInput(NSString *line);
NSString *PDDrainPythonOutput(void);
BOOL PDPythonWaitingForInput(void);
BOOL PDSubmitPythonEOF(void);
void PDResetPythonConsole(void);
NS_ASSUME_NONNULL_END
