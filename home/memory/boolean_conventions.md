---
name: Boolean conventions
description: One truthy/falsey word list for every boolean a program or script reads; never compare with a literal
type: user
---

# Boolean handling

Every boolean that is read (configuration, environment, flag, form field, cookie, query, prompt reply) goes through one helper pair, case-insensitive and trimmed. Never compare a value with a literal `yes`, `no`, `1`, `0`, `true`, `false` or `on`.

## Words

Truthy:

```
1 y t yes true on ok okay enable enabled yep yup yeah ja aye si oui da hai
affirmative accept allow grant agree approve confirm permit include active
sure totally always
```

Falsey:

```
0 n f no false off disable disabled nope nah nay nee nix nein non niet iie lie
negative reject block revoke deny disagree decline cancel forbid exclude
inactive noway never none
```

## Rules

- Empty or unset takes the default.
- `NO_COLOR` is not a boolean: any non-empty value disables color, so it never goes through these helpers.
- An unrecognized configuration value is warned once and ignored, so the next lower layer applies; startup never stops.
- Unrecognized input from a user is an error (HTTP: `422 VALIDATION_FAILED`).
- `ask` is neither truthy nor falsey: it means prompt the user and read the reply with the same words. An empty reply takes the prompt's default, any other unrecognized reply asks again, and with no TTY (service, non-interactive run) the default applies. On a setting that does not offer it, `ask` is invalid.
- A retention field that also accepts `none` treats it by its own rule.

## Helper names

- Go: `config.ParseBoolOrDefault()` for configuration input (files, environment, flags), `config.ParseBool()` for request input, `config.IsTruthy()` / `config.IsFalsy()` only where an empty or invalid value simply means no (never `strconv.ParseBool`)
- Rust: `config::parse_bool_or_default` for configuration input, `config::parse_bool` for request input, `config::is_truthy` / `config::is_falsy` only where empty or invalid means no
- Kotlin/Android: `String.isTruthy()`, `String.isFalsey()`
- Shell: `__is_true`, `__is_false` (see `script_conventions.md`)
- Other languages: an `is_truthy` / `is_falsey` pair in the language's naming style
