#import <Foundation/Foundation.h>
NS_ASSUME_NONNULL_BEGIN
NSString *PDGitInitialize(NSURL *root, int *status);
NSString *PDGitStatus(NSURL *root, int *status);
NSString *PDGitStage(NSURL *root, NSString *path, int *status);
NSString *PDGitCommit(NSURL *root, NSString *name, NSString *email, NSString *message, int *status);
NS_ASSUME_NONNULL_END
