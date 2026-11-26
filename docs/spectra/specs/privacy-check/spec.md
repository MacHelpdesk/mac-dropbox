# privacy-check Specification

## Purpose

`scripts/check-privacy.sh` fails when a tracked file in this public repository holds details of someone's environment or account. CI runs it on every push and pull request, and maintainers run it before each commit.

## Requirements

### Requirement: The check flags email addresses outside the example domains

`scripts/check-privacy.sh` SHALL search every tracked text file (except itself) for email addresses of the form local part, `@`, and a domain with at least one dot and a top-level label of two or more letters. Every address whose domain is not `example.com`, `example.org`, `example.net` or a subdomain of one of them SHALL make the check print a block headed `email address:` that lists each such address as `file:line:address`, and SHALL make it exit 1. The script SHALL judge each address on a line on its own, so an address at an example domain does not hide another address on the same line. A string without a top-level label, such as `user@localhost`, is not an address.

#### Scenario: a real address fails the check

- **WHEN** a tracked file holds an address at a domain other than the example domains
- **THEN** the check prints the `email address:` block naming that file and line, and exits 1

##### Example: addresses that are flagged

| Tracked file holds | Exit | Notes |
| --- | --- | --- |
| a `created_by:` line with a name and an address at a webmail domain in angle brackets | 1 | the form Spectra writes into `.openspec.yaml` |
| an address whose domain has a subdomain and a hyphen, at a two-letter country top-level domain | 1 | multi-label domain |

##### Example: an example address does not hide a real one on the same line

- **GIVEN** a tracked file with one line holding an address at `example.com` followed by an address at a webmail domain
- **WHEN** `scripts/check-privacy.sh` runs
- **THEN** it exits 1

#### Scenario: placeholders pass the check

- **WHEN** the only address-like strings in the tracked files are at the example domains, or have no top-level label
- **THEN** the check prints `privacy check passed` and exits 0

##### Example: allowed values

| Tracked file holds | Exit |
| --- | --- |
| `contact user@example.com` | 0 |
| `x@sub.example.org` | 0 |
| `y@example.net` | 0 |
| `Refs #9 @ 3 GB` | 0 |
| `user@localhost` | 0 |

---
### Requirement: The check keeps its three earlier rules

`scripts/check-privacy.sh` SHALL keep failing, with exit 1, on a full IPv4 address in a private range (10/8, 172.16/12, 192.168/16, 169.254/16), on an absolute home path (`/Users/<name>/` or `/home/<name>/`, with no exception for any name), and on a UUID other than the all-zero UUID. It SHALL pass on RFC 5737 documentation addresses and on the all-zero UUID.

#### Scenario: earlier rules still apply

- **WHEN** a tracked file holds a private IPv4 address, a home path, or a non-zero UUID
- **THEN** the check exits 1

##### Example: earlier rules flag and allow

| Tracked file holds | Exit |
| --- | --- |
| a 192.168 address with all four parts | 1 |
| a home path under `/Users/` followed by a user name | 1 |
| a UUID with non-zero hexadecimal digits | 1 |
| `ip 192.0.2.10` | 0 |
| `id 00000000-0000-0000-0000-000000000000` | 0 |
