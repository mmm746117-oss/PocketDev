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

NSString *PDGitStage(NSURL *root, NSString *path, int *status) {
    *status = -1;
    if (!path.length || [path hasPrefix:@"/"] || [path containsString:@"\\"]) return @"Invalid relative path.";
    for (NSString *part in [path componentsSeparatedByString:@"/"]) {
        if (!part.length || [part isEqualToString:@"."] || [part isEqualToString:@".."] ||
            [part caseInsensitiveCompare:@".git"] == NSOrderedSame) return @"Invalid relative path.";
    }
    NSURL *file = [root URLByAppendingPathComponent:path];
    NSString *prefix = [[root URLByResolvingSymlinksInPath].path stringByAppendingString:@"/"];
    if (![[file URLByResolvingSymlinksInPath].path hasPrefix:prefix]) return @"Path outside workspace.";
    NSNumber *regular = nil;
    if (![file getResourceValue:&regular forKey:NSURLIsRegularFileKey error:nil] || !regular.boolValue)
        return @"Only existing regular files can be staged.";
    int rc = git_libgit2_init();
    if (rc < 0) return PDGitError(rc, status);
    git_repository *repo = NULL;
    git_index *index = NULL;
    rc = PDGitOpen(&repo, root);
    if (!rc) rc = git_repository_index(&index, repo);
    if (!rc) rc = git_index_add_bypath(index, path.fileSystemRepresentation);
    if (!rc) rc = git_index_write(index);
    NSString *result = rc < 0 ? PDGitError(rc, status) : @"File staged.";
    *status = rc;
    git_index_free(index);
    git_repository_free(repo);
    git_libgit2_shutdown();
    return result;
}

NSString *PDGitCommit(NSURL *root, NSString *name, NSString *email, NSString *message, int *status) {
    *status = -1;
    NSCharacterSet *space = NSCharacterSet.whitespaceAndNewlineCharacterSet;
    if (![name stringByTrimmingCharactersInSet:space].length ||
        ![email stringByTrimmingCharactersInSet:space].length ||
        ![message stringByTrimmingCharactersInSet:space].length) return @"Author name, email and message required.";
    int rc = git_libgit2_init();
    if (rc < 0) return PDGitError(rc, status);
    git_repository *repo = NULL;
    git_index *index = NULL;
    git_tree *tree = NULL;
    git_commit *parent = NULL;
    git_reference *head = NULL;
    git_signature *signature = NULL;
    git_oid treeID, commitID;
    NSString *result = nil;
    rc = PDGitOpen(&repo, root);
    if (!rc && git_repository_state(repo) != GIT_REPOSITORY_STATE_NONE) {
        result = @"Finish the existing repository operation first."; rc = -1;
    }
    if (!rc) rc = git_repository_index(&index, repo);
    if (!rc && git_index_has_conflicts(index)) { result = @"Resolve index conflicts first."; rc = -1; }
    if (!rc) rc = git_index_write_tree(&treeID, index);
    if (!rc) rc = git_tree_lookup(&tree, repo, &treeID);
    if (!rc) {
        rc = git_repository_head(&head, repo);
        if (rc == GIT_EUNBORNBRANCH) rc = 0;
        else if (!rc) rc = git_commit_lookup(&parent, repo, git_reference_target(head));
    }
    if (!rc && ((parent && git_oid_equal(&treeID, git_commit_tree_id(parent))) ||
                (!parent && git_tree_entrycount(tree) == 0))) {
        result = @"No staged changes."; rc = -1;
    }
    if (!rc) rc = git_signature_now(&signature, name.UTF8String, email.UTF8String);
    if (!rc) {
        const git_commit *parents[] = {parent};
        rc = git_commit_create(&commitID, repo, "HEAD", signature, signature, NULL,
                               message.UTF8String, tree, parent ? 1 : 0, parent ? parents : NULL);
    }
    if (!result) {
        if (rc < 0) result = PDGitError(rc, status);
        else { char hex[GIT_OID_HEXSZ + 1]; git_oid_tostr(hex, sizeof(hex), &commitID); result = [NSString stringWithFormat:@"Committed %s", hex]; }
    }
    *status = rc;
    git_signature_free(signature);
    git_reference_free(head);
    git_commit_free(parent);
    git_tree_free(tree);
    git_index_free(index);
    git_repository_free(repo);
    git_libgit2_shutdown();
    return result;
}
