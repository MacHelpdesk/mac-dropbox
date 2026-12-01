## 1. Fixes

- [x] 1.1 For "input without a word the mode looks for starts no second process" and "a path that reaches a Dropbox folder through a symbolic link counts", add the new rows of `spec-example: skill-trigger-hooks / quick-exit exemption and the form-feed boundary` and `spec-example: skill-trigger-hooks / walking inside Library/CloudStorage and other link-walk cases` to tests/test_hooks.sh; see the leading-space row fail.
- [x] 1.2 Accept whitespace escapes in the skill-hint.sh exemption and compare the CloudStorage prefix case-insensitively in hint.js; all tests pass. [after: 1.1]
