## 1. Tests first

- [ ] 1.1 `tests/test_privacy.sh` exists and runs `scripts/check-privacy.sh` in a throwaway git repository whose only tracked file holds one sample; its samples are built from pieces so the test file itself passes the check. Test for Example "addresses that are flagged" (marker `spec-example: privacy-check / addresses that are flagged`): both samples exit 1. Verified by running `/bin/bash tests/test_privacy.sh` against the three-rule script and seeing these cases fail, as intended.
- [ ] 1.2 Test for Example "an example address does not hide a real one on the same line" (marker `spec-example: privacy-check / an example address does not hide a real one on the same line`): the mixed line exits 1. Verified by `/bin/bash tests/test_privacy.sh` failing on it against the three-rule script. [after: 1.1]
- [ ] 1.3 Test for Example "allowed values" (marker `spec-example: privacy-check / allowed values`): each value exits 0. Verified by `/bin/bash tests/test_privacy.sh`. [after: 1.1]
- [ ] 1.4 Test for Example "earlier rules flag and allow" (marker `spec-example: privacy-check / earlier rules flag and allow`): the three flagged samples exit 1 and the two placeholders exit 0. Verified by `/bin/bash tests/test_privacy.sh`. [after: 1.1]

## 2. Email rule

- [ ] 2.1 The requirement "The check flags email addresses outside the example domains" holds: `scripts/check-privacy.sh` adds rule 4 (header comment, `EMAIL` and `EXAMPLE_EMAIL` patterns, a `git grep -o` block that judges each address on its own, and example.com in the failure message), and the requirement "The check keeps its three earlier rules" holds because rules 1–3 are byte-identical. Verified by `/bin/bash tests/test_privacy.sh` passing every case and by `git diff` showing no change to rules 1–3. [after: 1.2, 1.3, 1.4]

## 3. Repository content

- [ ] 3.1 No tracked file holds an address outside the example domains: the four archived `.openspec.yaml` files and this change's own `.openspec.yaml` keep the name in `created_by` and `archived_by` and drop the address. Verified by `bash scripts/check-privacy.sh` printing `privacy check passed` with every change staged, and by `spectra validate --specs` passing. [after: 2.1]
- [ ] 3.2 `CLAUDE.md` tells maintainers that Spectra writes the git address into `.openspec.yaml` and that it is removed after every `spectra new change` or `spectra archive`, and that the privacy check catches a missed one. Verified by content review of the 紀律 section.
- [ ] 3.3 Every `tests/test_*.sh` passes under `/bin/bash`, and `scripts/check-version-bump.sh origin/main` reports that `plugin/` is unchanged. Verified by running both. [after: 3.1, 3.2]
