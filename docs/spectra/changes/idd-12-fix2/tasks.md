## 1. Tests first

- [x] 1.1 Test for Example "an example address does not hide a real one on the same line" (marker `spec-example: privacy-check / an example address does not hide a real one on the same line`): both orders exit 1. Verified by `/bin/bash tests/test_privacy.sh`; the reversed order also fails against a copy of the script without `-o`.
- [x] 1.2 Test for Example "the local part is taken whole" (marker `spec-example: privacy-check / the local part is taken whole`): both cases exit 1 and the single-quote case reports the whole address. Verified by `/bin/bash tests/test_privacy.sh` failing on them against the round-2 script.
- [x] 1.3 Test for Example "case and label boundaries" (marker `spec-example: privacy-check / case and label boundaries`): the three allowed rows exit 0 and the look-alike rows exit 1. Verified by `/bin/bash tests/test_privacy.sh` failing on the allowed rows against the round-2 script.
- [x] 1.4 Test for Example "git colour configuration does not change the result" (marker `spec-example: privacy-check / git colour configuration does not change the result`): exits 0 with `color.ui=always` set in the throwaway repository. Verified by `/bin/bash tests/test_privacy.sh` failing on it against the round-2 script.

## 2. The rule

- [x] 2.1 The modified requirement "The check flags email addresses outside the example domains" holds: `scripts/check-privacy.sh` uses an atext local part and a whole-label domain, strips the trailing boundary character from each match, filters example domains case-insensitively on the complete domain, and runs `git grep --no-color`; rules 1–3 and the failure message are unchanged. Verified by `/bin/bash tests/test_privacy.sh` passing every case, `bash scripts/check-privacy.sh` passing on the repository, and `git diff` showing rules 1–3 untouched. [after: 1.1, 1.2, 1.3, 1.4]
- [x] 2.2 Every `tests/test_*.sh` passes under `/bin/bash`, `spectra validate --specs` passes, and `scripts/check-version-bump.sh origin/main` reports `plugin/` unchanged. Verified by running all three. [after: 2.1]
