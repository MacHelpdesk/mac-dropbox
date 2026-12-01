## 1. Label boundary and punctuation

- [x] 1.1 For "The check flags email addresses outside the example domains", add the four rows of `spec-example: privacy-check / case and label boundaries` to tests/test_privacy.sh; see the digit-label row fail.
- [x] 1.2 In scripts/check-privacy.sh take a dot after the top-level label as a boundary only when no label character follows it, and strip the trailing punctuation before the example check; all tests pass. [after: 1.1]
