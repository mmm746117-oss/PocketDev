#import <Foundation/Foundation.h>
NS_ASSUME_NONNULL_BEGIN
NSString *PDRunPython(NSString *source, NSURL *library, int *status);
void PDRequestPythonStop(void);
BOOL PDSubmitPythonInput(NSString *line);
NSString *PDDrainPythonOutput(void);
BOOL PDPythonWaitingForInput(void);
BOOL PDSubmitPythonEOF(void);
void PDResetPythonConsole(void);
NS_ASSUME_NONNULL_END
