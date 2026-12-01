## MODIFIED Requirements

### Requirement: The check flags email addresses outside the example domains

`scripts/check-privacy.sh` SHALL search every tracked text file (except itself) for email addresses of the form local part, `@`, and a domain. The local part SHALL be one or more RFC 5322 atext characters (letters, digits and ``!#$%&'*+/=?^_`{|}~-``) or dots. The domain SHALL be taken as whole labels: one or more labels of letters, digits and hyphens each followed by a dot, then a top-level label of two or more letters that is not followed by a letter, a digit, a hyphen, or a dot that is itself followed by a letter, a digit or a hyphen. Punctuation after the top-level label (such as a sentence-ending dot, `,` or `>`) is not part of the address. A string whose last label is not all letters, or that has no top-level label, such as `user@localhost`, is not an address. Every address whose complete domain is not `example.com`, `example.org`, `example.net` or a subdomain of one of them, compared case-insensitively, SHALL make the check print a block headed `email address:` that lists each such address as `file:line:address`, and SHALL make it exit 1. The script SHALL judge each address on a line on its own, in either order, so an address at an example domain does not hide another address on the same line, and an example domain in a file's path does not hide an address in that file. The result SHALL NOT depend on git's colour configuration.

#### Scenario: a real address fails the check

- **WHEN** a tracked file holds an address at a domain other than the example domains
- **THEN** the check prints the `email address:` block naming that file and line, and exits 1

##### Example: addresses that are flagged

| Tracked file holds | Exit | Notes |
| --- | --- | --- |
| a `created_by:` line with a name and an address at a webmail domain in angle brackets | 1 | the form Spectra writes into `.openspec.yaml` |
| an address whose domain has a subdomain and a hyphen, at a two-letter country top-level domain | 1 | multi-label domain |

##### Example: an example address does not hide a real one on the same line

| Tracked file holds, on one line | Exit |
| --- | --- |
| an address at `example.com`, then an address at a webmail domain | 1 |
| an address at a webmail domain, then an address at `example.com` | 1 |

##### Example: the local part is taken whole

| Tracked file holds | Exit | Reported |
| --- | --- | --- |
| an address at a webmail domain whose local part contains a single quote | 1 | the whole address, including the part before the quote |
| an address at a webmail domain whose local part is a single `!` | 1 | the whole address |

#### Scenario: placeholders pass the check

- **WHEN** the only address-like strings in the tracked files are at the example domains in any letter case, or are not addresses by the definition above
- **THEN** the check prints `privacy check passed` and exits 0

##### Example: allowed values

| Tracked file holds | Exit |
| --- | --- |
| `contact user@example.com` | 0 |
| `x@sub.example.org` | 0 |
| `y@example.net` | 0 |
| `Refs #9 @ 3 GB` | 0 |
| `user@localhost` | 0 |

##### Example: case and label boundaries

| Tracked file holds | Exit | Notes |
| --- | --- | --- |
| the local part `user`, `@`, and `EXAMPLE.COM` in capitals | 0 | example domains compare case-insensitively |
| the local part `x`, `@`, and `Sub.Example.Org` in mixed case | 0 | subdomain, mixed case |
| the local part `u`, `@`, and a domain `host.` followed by `test123` | 0 | the last label has digits, so this is not an address |
| the local part `u`, `@`, and a domain `host.ab.` followed by `test123` | 0 | the last label has digits; `host.ab` is not taken as the domain |
| the local part `u`, `@`, and `example.com`, then `.` and the end of the line | 0 | a sentence dot after an example address |
| the local part `u`, `@`, and `example.com` inside `<` and `>`, then `,` | 0 | punctuation around an example address |
| the local part `u`, `@`, and `gmail.com`, then `.` and the end of the line | 1 | a sentence dot after a real address |
| an address at `example.com.evil.tw` or at `example.community` | 1 | the complete domain is not an example domain |

##### Example: git colour configuration does not change the result

- **GIVEN** a repository whose git configuration sets `color.ui` to `always` and whose only tracked file holds `contact user@example.com`
- **WHEN** `scripts/check-privacy.sh` runs
- **THEN** it prints `privacy check passed` and exits 0
