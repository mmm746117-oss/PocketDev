#import "PDGit.h"
#include <git2.h>
#include <git2/sys/errors.h>

static int PDGitNetworkInit(void) {
    int rc = git_libgit2_init();
    if (rc < 0) return rc;
    git_libgit2_opts(GIT_OPT_SET_SERVER_CONNECT_TIMEOUT, 15000);
    git_libgit2_opts(GIT_OPT_SET_SERVER_TIMEOUT, 30000);
    return rc;
}
static NSString *PDGitError(int code, int *status) {
    *status = code;
    const git_error *error = git_error_last();
    return error && error->message ? [NSString stringWithUTF8String:error->message] ?: @"Git error" : @"Git error";
}
static BOOL PDGitMetadataSafe(NSURL *root, BOOL allowMissing) {
    NSURL *metadata = [root URLByAppendingPathComponent:@".git"];
    NSDictionary *attrs = [[NSFileManager defaultManager] attributesOfItemAtPath:metadata.path error:nil];
    if (!attrs) return allowMissing && ![[NSFileManager defaultManager] fileExistsAtPath:metadata.path];
    if (![attrs[NSFileType] isEqual:NSFileTypeDirectory]) return NO;
    NSString *expected = [[root URLByResolvingSymlinksInPath].path stringByAppendingPathComponent:@".git"];
    return [[metadata URLByResolvingSymlinksInPath].path isEqualToString:expected];
}
static int PDGitOpen(git_repository **repo, NSURL *root) {
    if (!PDGitMetadataSafe(root, NO)) {
        git_error_set_str(GIT_ERROR_REPOSITORY, "Expected a local .git directory, not a linked repository.");
        return -1;
    }
    int rc = git_repository_open_ext(repo, root.path.fileSystemRepresentation, GIT_REPOSITORY_OPEN_NO_SEARCH, NULL);
    if (!rc) {
        const char *workdir = git_repository_workdir(*repo);
        const char *gitdir = git_repository_path(*repo);
        NSString *expected = [root URLByResolvingSymlinksInPath].path;
        NSString *actual = workdir ? [[NSString stringWithUTF8String:workdir] stringByStandardizingPath] : nil;
        NSString *metadata = gitdir ? [[NSString stringWithUTF8String:gitdir] stringByStandardizingPath] : nil;
        if (![actual isEqualToString:expected] || ![metadata isEqualToString:[expected stringByAppendingPathComponent:@".git"]]) {
            git_repository_free(*repo); *repo = NULL;
            git_error_set_str(GIT_ERROR_REPOSITORY, "Repository paths do not match workspace.");
            return -1;
        }
    }
    return rc;
}
NSString *PDGitInitialize(NSURL *root, int *status) {
    if (!PDGitMetadataSafe(root, YES)) { *status = -1; return @"Unsafe repository metadata path."; }
    int rc = git_libgit2_init();
    if (rc < 0) return PDGitError(rc, status);
    git_repository *repo = NULL;
    git_repository_init_options options = GIT_REPOSITORY_INIT_OPTIONS_INIT;
    options.flags = GIT_REPOSITORY_INIT_NO_REINIT;
    options.initial_head = "main";
    BOOL existing = PDGitMetadataSafe(root, NO);
    rc = existing ? PDGitOpen(&repo, root) : git_repository_init_ext(&repo, root.path.fileSystemRepresentation, &options);
    NSString *result = rc < 0 ? PDGitError(rc, status) : (existing ? @"Repository already initialized." : @"Initialized Git repository.");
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
            NSMutableArray *labels = [NSMutableArray array];
            unsigned int flags = entry->status;
            if (flags & GIT_STATUS_INDEX_NEW) [labels addObject:@"Staged new"];
            if (flags & GIT_STATUS_INDEX_MODIFIED) [labels addObject:@"Staged modified"];
            if (flags & GIT_STATUS_INDEX_DELETED) [labels addObject:@"Staged deleted"];
            if (flags & GIT_STATUS_INDEX_RENAMED) [labels addObject:@"Staged renamed"];
            if (flags & GIT_STATUS_INDEX_TYPECHANGE) [labels addObject:@"Staged type change"];
            if (flags & GIT_STATUS_WT_NEW) [labels addObject:@"Untracked"];
            if (flags & GIT_STATUS_WT_MODIFIED) [labels addObject:@"Modified"];
            if (flags & GIT_STATUS_WT_DELETED) [labels addObject:@"Deleted"];
            if (flags & GIT_STATUS_WT_RENAMED) [labels addObject:@"Renamed"];
            if (flags & GIT_STATUS_WT_TYPECHANGE) [labels addObject:@"Type changed"];
            if (flags & GIT_STATUS_CONFLICTED) [labels addObject:@"Conflict"];
            if (delta) [output appendFormat:@"%@: %s\n", labels.count ? [labels componentsJoinedByString:@", "] : @"Changed", delta->new_file.path ?: delta->old_file.path ?: ""];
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

static int PDDiffLine(const git_diff_delta *delta, const git_diff_hunk *hunk, const git_diff_line *line, void *payload) {
    NSMutableData *data = (__bridge NSMutableData *)payload;
    if (data.length + line->content_len + 1 > 65536) return GIT_EUSER;
    if (line->origin == '+' || line->origin == '-' || line->origin == ' ') [data appendBytes:&line->origin length:1];
    [data appendBytes:line->content length:line->content_len];
    return 0;
}
NSString *PDGitDiff(NSURL *root, BOOL staged, int *status) {
    int rc = git_libgit2_init();
    if (rc < 0) return PDGitError(rc, status);
    git_repository *repo = NULL;
    git_diff *diff = NULL;
    git_tree *tree = NULL;
    git_object *head = NULL;
    rc = PDGitOpen(&repo, root);
    if (!rc && staged) {
        rc = git_revparse_single(&head, repo, "HEAD^{tree}");
        if (rc == GIT_ENOTFOUND || rc == GIT_EUNBORNBRANCH) rc = 0;
        if (!rc && head) tree = (git_tree *)head;
        if (!rc) rc = git_diff_tree_to_index(&diff, repo, tree, NULL, NULL);
    } else if (!rc) rc = git_diff_index_to_workdir(&diff, repo, NULL, NULL);
    NSMutableData *data = [NSMutableData data];
    if (!rc) rc = git_diff_print(diff, GIT_DIFF_FORMAT_PATCH, PDDiffLine, (__bridge void *)data);
    BOOL truncated = rc == GIT_EUSER;
    NSString *result = nil;
    if (rc < 0 && !truncated) result = PDGitError(rc, status);
    else {
        result = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] ?: @"Diff contains non-UTF8 content.";
        if (!result.length) result = @"No changes.";
        if (truncated) result = [result stringByAppendingString:@"\n[Diff truncated]"];
        rc = 0;
    }
    *status = rc;
    git_diff_free(diff); git_object_free(head); git_repository_free(repo); git_libgit2_shutdown();
    return result;
}
NSString *PDGitBranches(NSURL *root, int *status) {
    int rc = git_libgit2_init();
    if (rc < 0) return PDGitError(rc, status);
    git_repository *repo = NULL;
    git_branch_iterator *iterator = NULL;
    git_reference *ref = NULL;
    git_branch_t type;
    NSMutableString *output = [NSMutableString string];
    rc = PDGitOpen(&repo, root);
    if (!rc) rc = git_branch_iterator_new(&iterator, repo, GIT_BRANCH_LOCAL);
    if (!rc) {
        size_t count = 0;
        while ((rc = git_branch_next(&ref, &type, iterator)) == 0) {
            const char *name = NULL;
            if (!git_branch_name(&name, ref) && name) [output appendFormat:@"%s %s\n", git_branch_is_head(ref) == 1 ? "*" : " ", name];
            git_reference_free(ref); ref = NULL;
            if (++count >= 1000) { [output appendString:@"[Branch list truncated]"]; break; }
        }
        if (rc == GIT_ITEROVER) rc = 0;
    }
    NSString *result = rc < 0 ? PDGitError(rc, status) : (output.length ? output : @"No committed branches yet.");
    *status = rc;
    git_reference_free(ref); git_branch_iterator_free(iterator); git_repository_free(repo); git_libgit2_shutdown();
    return result;
}
NSString *PDGitCreateBranch(NSURL *root, NSString *name, int *status) {
    int rc = git_libgit2_init();
    if (rc < 0) return PDGitError(rc, status);
    git_repository *repo = NULL;
    git_object *head = NULL;
    git_reference *branch = NULL;
    rc = PDGitOpen(&repo, root);
    if (!rc) rc = git_revparse_single(&head, repo, "HEAD^{commit}");
    if (!rc) rc = git_branch_create(&branch, repo, name.UTF8String, (git_commit *)head, 0);
    NSString *result = rc < 0 ? PDGitError(rc, status) : @"Branch created.";
    *status = rc;
    git_reference_free(branch); git_object_free(head); git_repository_free(repo); git_libgit2_shutdown();
    return result;
}

NSString *PDGitSwitchBranch(NSURL *root, NSString *name, int *status) {
    int rc = git_libgit2_init();
    if (rc < 0) return PDGitError(rc, status);
    git_repository *repo = NULL;
    git_reference *branch = NULL;
    git_object *target = NULL;
    git_status_list *list = NULL;
    NSString *result = nil;
    rc = PDGitOpen(&repo, root);
    if (!rc && git_repository_state(repo) != GIT_REPOSITORY_STATE_NONE) {
        result = @"Finish the current Git operation first."; rc = -1;
    }
    if (!rc) {
        git_status_options options = GIT_STATUS_OPTIONS_INIT;
        options.flags = GIT_STATUS_OPT_INCLUDE_UNTRACKED | GIT_STATUS_OPT_RECURSE_UNTRACKED_DIRS;
        rc = git_status_list_new(&list, repo, &options);
    }
    if (!rc && git_status_list_entrycount(list)) {
        result = @"Commit or remove changes before switching branches."; rc = -1;
    }
    if (!rc) rc = git_branch_lookup(&branch, repo, name.UTF8String, GIT_BRANCH_LOCAL);
    if (!rc) rc = git_reference_peel(&target, branch, GIT_OBJECT_COMMIT);
    if (!rc) {
        git_checkout_options options = GIT_CHECKOUT_OPTIONS_INIT;
        options.checkout_strategy = GIT_CHECKOUT_SAFE;
        rc = git_checkout_tree(repo, target, &options);
    }
    if (!rc) rc = git_repository_set_head(repo, git_reference_name(branch));
    if (!result) result = rc < 0 ? PDGitError(rc, status) : @"Branch switched.";
    *status = rc;
    git_status_list_free(list); git_object_free(target); git_reference_free(branch);
    git_repository_free(repo); git_libgit2_shutdown();
    return result;
}
NSString *PDGitStageAll(NSURL *root, int *status) {
    int rc = git_libgit2_init();
    if (rc < 0) return PDGitError(rc, status);
    git_repository *repo = NULL;
    git_index *index = NULL;
    rc = PDGitOpen(&repo, root);
    if (!rc) rc = git_repository_index(&index, repo);
    NSString *result = nil;
    if (!rc && git_index_has_conflicts(index)) { result = @"Resolve conflicts first."; rc = -1; }
    if (!rc) rc = git_index_update_all(index, NULL, NULL, NULL);
    if (!rc) rc = git_index_add_all(index, NULL, GIT_INDEX_ADD_DEFAULT, NULL, NULL);
    if (!rc) rc = git_index_write(index);
    if (!result) result = rc < 0 ? PDGitError(rc, status) : @"All changes staged.";
    *status = rc;
    git_index_free(index); git_repository_free(repo); git_libgit2_shutdown();
    return result;
}

NSString *PDGitUnstageAll(NSURL *root, int *status) {
    int rc = git_libgit2_init();
    if (rc < 0) return PDGitError(rc, status);
    git_repository *repo = NULL;
    git_index *index = NULL;
    git_object *tree = NULL;
    NSString *result = nil;
    rc = PDGitOpen(&repo, root);
    if (!rc && git_repository_state(repo) != GIT_REPOSITORY_STATE_NONE) { result = @"Finish the current Git operation first."; rc = -1; }
    if (!rc) rc = git_repository_index(&index, repo);
    if (!rc && git_index_has_conflicts(index)) { result = @"Resolve conflicts first."; rc = -1; }
    if (!rc) {
        if (git_repository_head_unborn(repo) == 1) rc = git_index_clear(index);
        else {
            rc = git_revparse_single(&tree, repo, "HEAD^{tree}");
            if (!rc) rc = git_index_read_tree(index, (git_tree *)tree);
        }
    }
    if (!rc) rc = git_index_write(index);
    if (!result) result = rc < 0 ? PDGitError(rc, status) : @"All changes unstaged. Working files preserved.";
    *status = rc;
    git_object_free(tree); git_index_free(index); git_repository_free(repo); git_libgit2_shutdown();
    return result;
}

NSString *PDGitRemoteProbe(NSString *url, int *status) {
    *status = -1;
    NSURLComponents *parts = [NSURLComponents componentsWithString:url];
    if (![parts.scheme.lowercaseString isEqualToString:@"https"] || !parts.host.length ||
        parts.user || parts.password || parts.query || parts.fragment) return @"Use a plain HTTPS repository URL without credentials.";
    int rc = PDGitNetworkInit();
    if (rc < 0) return PDGitError(rc, status);
    git_remote *remote = NULL;
    rc = git_remote_create_detached(&remote, url.UTF8String);
    git_remote_callbacks callbacks = GIT_REMOTE_CALLBACKS_INIT;
    git_proxy_options proxy = GIT_PROXY_OPTIONS_INIT;
    if (!rc) rc = git_remote_connect(remote, GIT_DIRECTION_FETCH, &callbacks, &proxy, NULL);
    const git_remote_head **heads = NULL;
    size_t count = 0;
    if (!rc) rc = git_remote_ls(&heads, &count, remote);
    NSString *result = rc < 0 ? PDGitError(rc, status) : [NSString stringWithFormat:@"HTTPS connection verified; %zu advertised refs.", count];
    *status = rc;
    if (remote) git_remote_disconnect(remote);
    git_remote_free(remote);
    git_libgit2_shutdown();
    return result;
}

static BOOL PDHTTPSURL(NSString *url) {
    NSURLComponents *parts = [NSURLComponents componentsWithString:url];
    return [parts.scheme.lowercaseString isEqualToString:@"https"] && parts.host.length &&
        !parts.user && !parts.password && !parts.query && !parts.fragment;
}
typedef struct { const char *username; const char *token; const char *url; BOOL attempted; } PDCredentials;
static int PDCredentialCallback(git_credential **out, const char *url, const char *username, unsigned int allowed, void *payload) {
    PDCredentials *auth = payload;
    if (!auth || auth->attempted || !auth->token || !*auth->token || !url || strcmp(url, auth->url) != 0 ||
        !(allowed & GIT_CREDENTIAL_USERPASS_PLAINTEXT)) return GIT_PASSTHROUGH;
    auth->attempted = YES;
    return git_credential_userpass_plaintext_new(out, auth->username, auth->token);
}
NSString *PDGitClone(NSURL *root, NSString *url, NSString *folder, NSString *username, NSString *token, int *status) {
    *status = -1;
    if (!PDHTTPSURL(url)) return @"Plain HTTPS URL required.";
    NSCharacterSet *allowed = [NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-"];
    if (!folder.length || folder.length > 100 || [folder rangeOfCharacterFromSet:allowed.invertedSet].location != NSNotFound)
        return @"Use a new folder name containing letters, numbers, hyphens or underscores.";
    NSURL *destination = [root URLByAppendingPathComponent:folder isDirectory:YES];
    NSError *error = nil;
    if (![[NSFileManager defaultManager] createDirectoryAtURL:destination withIntermediateDirectories:NO attributes:nil error:&error])
        return @"Clone destination must be a new folder.";
    int rc = PDGitNetworkInit();
    if (rc < 0) return PDGitError(rc, status);
    git_repository *repo = NULL;
    git_clone_options options = GIT_CLONE_OPTIONS_INIT;
    PDCredentials auth = {username.UTF8String, token.UTF8String, url.UTF8String, NO};
    options.fetch_opts.callbacks.credentials = PDCredentialCallback;
    options.fetch_opts.callbacks.payload = &auth;
    options.fetch_opts.follow_redirects = GIT_REMOTE_REDIRECT_NONE;
    rc = git_clone(&repo, url.UTF8String, destination.path.fileSystemRepresentation, &options);
    NSString *result = rc < 0 ? PDGitError(rc, status) : [NSString stringWithFormat:@"Cloned into %@.", folder];
    *status = rc;
    git_repository_free(repo); git_libgit2_shutdown();
    // Preserve partial files on failure rather than recursively deleting a potentially changed path.
    return result;
}
NSString *PDGitFetch(NSURL *root, NSString *username, NSString *token, NSString *expectedURL, int *status) {
    int rc = PDGitNetworkInit();
    if (rc < 0) return PDGitError(rc, status);
    git_repository *repo = NULL;
    git_remote *remote = NULL;
    NSString *result = nil;
    rc = PDGitOpen(&repo, root);
    if (!rc) rc = git_remote_lookup(&remote, repo, "origin");
    if (!rc) {
        const char *url = git_remote_url(remote);
        if (!url || !PDHTTPSURL([NSString stringWithUTF8String:url])) {
            result = @"Origin must use plain HTTPS."; rc = -1;
        } else if (token.length && ![expectedURL isEqualToString:[NSString stringWithUTF8String:url]]) {
            result = @"Credential destination mismatch. Enter the exact origin URL."; rc = -1;
        }
    }
    if (!rc) {
        git_fetch_options options = GIT_FETCH_OPTIONS_INIT;
        PDCredentials auth = {username.UTF8String, token.UTF8String, git_remote_url(remote), NO};
        options.callbacks.credentials = PDCredentialCallback;
        options.callbacks.payload = &auth;
        options.follow_redirects = GIT_REMOTE_REDIRECT_NONE;
        rc = git_remote_fetch(remote, NULL, &options, NULL);
    }
    if (!result) result = rc < 0 ? PDGitError(rc, status) : @"Fetched origin. Working files unchanged.";
    *status = rc;
    git_remote_free(remote); git_repository_free(repo); git_libgit2_shutdown();
    return result;
}

NSString *PDGitPull(NSURL *root, NSString *username, NSString *token, NSString *expectedURL, int *status) {
    NSString *fetch = PDGitFetch(root, username, token, expectedURL, status);
    if (*status) return fetch;
    int rc = PDGitNetworkInit();
    if (rc < 0) return PDGitError(rc, status);
    git_repository *repo = NULL;
    git_reference *head = NULL, *upstream = NULL, *updated = NULL;
    git_object *target = NULL;
    git_status_list *list = NULL;
    NSString *result = nil;
    rc = PDGitOpen(&repo, root);
    if (!rc && git_repository_state(repo) != GIT_REPOSITORY_STATE_NONE) { rc = -1; result = @"Finish current Git operation first."; }
    if (!rc) rc = git_repository_head(&head, repo);
    if (!rc && !git_reference_is_branch(head)) { rc = -1; result = @"A local branch is required."; }
    if (!rc) {
        git_status_options options = GIT_STATUS_OPTIONS_INIT;
        options.flags = GIT_STATUS_OPT_INCLUDE_UNTRACKED | GIT_STATUS_OPT_RECURSE_UNTRACKED_DIRS;
        rc = git_status_list_new(&list, repo, &options);
    }
    if (!rc && git_status_list_entrycount(list)) { rc = -1; result = @"Commit or remove working changes before pull."; }
    if (!rc) rc = git_branch_upstream(&upstream, head);
    if (!rc && strncmp(git_reference_name(upstream), "refs/remotes/origin/", strlen("refs/remotes/origin/")) != 0) { rc = -1; result = @"Only origin tracking branches are supported."; }
    if (!rc) {
        const git_oid *local = git_reference_target(head), *remote = git_reference_target(upstream);
        if (!local || !remote) { rc = -1; result = @"Missing branch target."; }
        else if (git_oid_equal(local, remote)) result = @"Already up to date.";
        else {
            int ahead = git_graph_descendant_of(repo, local, remote);
            int behind = git_graph_descendant_of(repo, remote, local);
            if (ahead < 0 || behind < 0) rc = ahead < 0 ? ahead : behind;
            else if (ahead) result = @"Local branch is ahead; no pull needed.";
            else if (!behind) { rc = -1; result = @"Branches diverged. Automatic merge refused."; }
            else {
                rc = git_object_lookup(&target, repo, remote, GIT_OBJECT_COMMIT);
                if (!rc) {
                    git_checkout_options options = GIT_CHECKOUT_OPTIONS_INIT;
                    options.checkout_strategy = GIT_CHECKOUT_SAFE;
                    rc = git_checkout_tree(repo, target, &options);
                }
                if (!rc) rc = git_reference_set_target(&updated, head, remote, "PocketDev: fast-forward pull");
                if (!rc) result = @"Fast-forward pull completed.";
            }
        }
    }
    if (!result) result = PDGitError(rc, status);
    *status = rc;
    git_status_list_free(list); git_object_free(target); git_reference_free(updated);
    git_reference_free(upstream); git_reference_free(head); git_repository_free(repo); git_libgit2_shutdown();
    return result;
}
typedef struct { PDCredentials auth; BOOL rejected; } PDPushContext;
static int PDPushCredential(git_credential **out, const char *url, const char *username, unsigned int allowed, void *payload) {
    PDPushContext *context = payload;
    return PDCredentialCallback(out, url, username, allowed, &context->auth);
}
static int PDPushStatus(const char *ref, const char *status, void *payload) {
    if (status) ((PDPushContext *)payload)->rejected = YES;
    return 0;
}
NSString *PDGitPush(NSURL *root, NSString *username, NSString *token, NSString *expectedURL, int *status) {
    int rc = PDGitNetworkInit();
    if (rc < 0) return PDGitError(rc, status);
    git_repository *repo = NULL;
    git_remote *remote = NULL;
    git_reference *head = NULL;
    NSString *result = nil;
    rc = PDGitOpen(&repo, root);
    if (!rc) rc = git_repository_head(&head, repo);
    if (!rc && !git_reference_is_branch(head)) { rc = -1; result = @"A local branch is required."; }
    if (!rc) rc = git_remote_lookup(&remote, repo, "origin");
    if (!rc) {
        const char *url = git_remote_pushurl(remote) ?: git_remote_url(remote);
        if (!url || !PDHTTPSURL([NSString stringWithUTF8String:url])) { rc = -1; result = @"Origin must use plain HTTPS."; }
        else if (!expectedURL.length || ![expectedURL isEqualToString:[NSString stringWithUTF8String:url]]) { rc = -1; result = @"Enter the exact push destination URL before pushing."; }
        else {
            PDPushContext context = {{username.UTF8String, token.UTF8String, url, NO}, NO};
            git_push_options options = GIT_PUSH_OPTIONS_INIT;
            options.follow_redirects = GIT_REMOTE_REDIRECT_NONE;
            options.callbacks.credentials = PDPushCredential;
            options.callbacks.push_update_reference = PDPushStatus;
            options.callbacks.payload = &context;
            NSString *spec = [NSString stringWithFormat:@"%s:%s", git_reference_name(head), git_reference_name(head)];
            char *refspec = (char *)spec.UTF8String;
            git_strarray refs = {&refspec, 1};
            rc = git_remote_push(remote, &refs, &options);
            if (!rc && context.rejected) { rc = -1; result = @"Remote rejected the push."; }
            if (!rc) {
                git_reference *upstream = NULL;
                int tracking = git_branch_upstream(&upstream, head);
                if (tracking == GIT_ENOTFOUND) {
                    const char *branch = git_reference_shorthand(head);
                    NSString *trackingName = [NSString stringWithFormat:@"origin/%s", branch];
                    int configured = git_branch_set_upstream(head, trackingName.UTF8String);
                    if (configured < 0) result = @"Push succeeded; upstream tracking could not be configured. Fetch origin before configuring tracking.";
                    else result = @"Push succeeded; upstream tracking configured.";
                } else if (tracking < 0) result = @"Push succeeded; upstream tracking could not be inspected.";
                git_reference_free(upstream);
            }
        }
    }
    if (!result) result = rc < 0 ? PDGitError(rc, status) : @"Pushed current branch to origin.";
    *status = rc;
    git_reference_free(head); git_remote_free(remote); git_repository_free(repo); git_libgit2_shutdown();
    return result;
}

NSString *PDGitOrigin(NSURL *root, int *status) {
    int rc = git_libgit2_init();
    if (rc < 0) return PDGitError(rc, status);
    git_repository *repo = NULL;
    git_remote *remote = NULL;
    rc = PDGitOpen(&repo, root);
    if (!rc) rc = git_remote_lookup(&remote, repo, "origin");
    NSString *result = nil;
    if (!rc) {
        const char *url = git_remote_url(remote);
        const char *push = git_remote_pushurl(remote) ?: url;
        if (url && push && PDHTTPSURL([NSString stringWithUTF8String:url]) && PDHTTPSURL([NSString stringWithUTF8String:push]))
            result = [NSString stringWithFormat:@"Fetch: %s\nPush: %s", url, push];
        else { rc = -1; result = @"Origin contains an unsupported URL; details hidden."; }
    }
    if (!result) result = rc < 0 ? @"No readable origin configured." : @"Origin unavailable.";
    *status = rc;
    git_remote_free(remote); git_repository_free(repo); git_libgit2_shutdown();
    return result;
}
NSString *PDGitAddOrigin(NSURL *root, NSString *url, int *status) {
    *status = -1;
    if (!PDHTTPSURL(url)) return @"Plain HTTPS URL required.";
    int rc = git_libgit2_init();
    if (rc < 0) return PDGitError(rc, status);
    git_repository *repo = NULL;
    git_remote *remote = NULL;
    rc = PDGitOpen(&repo, root);
    if (!rc) rc = git_remote_create(&remote, repo, "origin", url.UTF8String);
    NSString *result = rc < 0 ? PDGitError(rc, status) : @"Origin added. Existing remotes are never replaced.";
    *status = rc;
    git_remote_free(remote); git_repository_free(repo); git_libgit2_shutdown();
    return result;
}
