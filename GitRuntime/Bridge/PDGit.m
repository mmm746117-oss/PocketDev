#import "PDGit.h"
#include <git2.h>

static NSString *PDGitError(int code, int *status) {
    *status = code;
    const git_error *error = git_error_last();
    return error && error->message ? [NSString stringWithUTF8String:error->message] ?: @"Git error" : @"Git error";
}
static int PDGitOpen(git_repository **repo, NSURL *root) {
    return git_repository_open_ext(repo, root.path.fileSystemRepresentation, GIT_REPOSITORY_OPEN_NO_SEARCH, NULL);
}
NSString *PDGitInitialize(NSURL *root, int *status) {
    int rc = git_libgit2_init();
    if (rc < 0) return PDGitError(rc, status);
    git_repository *repo = NULL;
    git_repository_init_options options = GIT_REPOSITORY_INIT_OPTIONS_INIT;
    options.flags = GIT_REPOSITORY_INIT_NO_REINIT;
    options.initial_head = "main";
    rc = git_repository_init_ext(&repo, root.path.fileSystemRepresentation, &options);
    NSString *result = rc < 0 ? PDGitError(rc, status) : @"Initialized Git repository.";
    *status = rc;
    git_repository_free(repo);
    git_libgit2_shutdown();
    return result;
}
NSString *PDGitStatus(NSURL *root, int *status) {
    int rc = git_libgit2_init();
    if (rc < 0) return PDGitError(rc, status);
    git_repository *repo = NULL;
    git_status_list *list = NULL;
    rc = PDGitOpen(&repo, root);
    if (!rc) {
        git_status_options options = GIT_STATUS_OPTIONS_INIT;
        options.show = GIT_STATUS_SHOW_INDEX_AND_WORKDIR;
        options.flags = GIT_STATUS_OPT_INCLUDE_UNTRACKED | GIT_STATUS_OPT_RECURSE_UNTRACKED_DIRS;
        rc = git_status_list_new(&list, repo, &options);
    }
    NSMutableString *output = [NSMutableString string];
    if (!rc) {
        size_t count = git_status_list_entrycount(list);
        for (size_t i = 0; i < count && i < 1000; i++) {
            const git_status_entry *entry = git_status_byindex(list, i);
            const git_diff_delta *delta = entry->index_to_workdir ?: entry->head_to_index;
            if (delta) [output appendFormat:@"%u %s\n", entry->status, delta->new_file.path ?: delta->old_file.path ?: ""];
        }
        if (!count) [output appendString:@"Working tree clean."];
        if (count > 1000) [output appendString:@"[Status truncated]"];
    }
    NSString *result = rc < 0 ? PDGitError(rc, status) : output;
    *status = rc;
    git_status_list_free(list);
    git_repository_free(repo);
    git_libgit2_shutdown();
    return result;
}
