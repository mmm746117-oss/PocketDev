#import <Foundation/Foundation.h>
NS_ASSUME_NONNULL_BEGIN
NSString *PDGitInitialize(NSURL *root, int *status);
NSString *PDGitStatus(NSURL *root, int *status);
NSString *PDGitStage(NSURL *root, NSString *path, int *status);
NSString *PDGitCommit(NSURL *root, NSString *name, NSString *email, NSString *message, int *status);
NSString *PDGitDiff(NSURL *root, BOOL staged, int *status);
NSString *PDGitBranches(NSURL *root, int *status);
NSString *PDGitCreateBranch(NSURL *root, NSString *name, int *status);
NSString *PDGitSwitchBranch(NSURL *root, NSString *name, int *status);
NSString *PDGitStageAll(NSURL *root, int *status);
NSString *PDGitUnstageAll(NSURL *root, int *status);
NSString *PDGitRemoteProbe(NSString *url, int *status);
NSString *PDGitClone(NSURL *root, NSString *url, NSString *folder, NSString *username, NSString *token, int *status);
NSString *PDGitFetch(NSURL *root, NSString *username, NSString *token, NSString *expectedURL, int *status);
NSString *PDGitPull(NSURL *root, NSString *username, NSString *token, NSString *expectedURL, int *status);
NSString *PDGitPush(NSURL *root, NSString *username, NSString *token, NSString *expectedURL, int *status);
NSString *PDGitOrigin(NSURL *root, int *status);
NSString *PDGitAddOrigin(NSURL *root, NSString *url, int *status);
NS_ASSUME_NONNULL_END
