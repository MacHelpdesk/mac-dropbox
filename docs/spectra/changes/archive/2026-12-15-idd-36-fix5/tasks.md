## 1. Fix

- [x] 1.1 For "download paces its reads and stops when fileproviderd restarts": the SIGHUP trap in `dropbox-fix.sh`; tests for SIGHUP during the pause before the first read, between two files, and during a read; skill, README, CHANGELOG and CLAUDE.md.
