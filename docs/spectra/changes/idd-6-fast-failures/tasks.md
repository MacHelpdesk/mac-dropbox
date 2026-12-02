## 1. Fast failures

- [ ] 1.1 For "download stops after three consecutive fast failures" and "the skill explains a download stopped by refused reads", add a refusing mode to the dd stub and the tests tagged `spec-example: dropbox-local-files / four files refused` and `spec-example: dropbox-use-skill / fast-failure guidance`; see them fail.
- [ ] 1.2 Count fast failures in dropbox-fix.sh and add the Step 3 guidance; all tests pass. [after: 1.1]
