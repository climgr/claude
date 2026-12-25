# TODO

- [ ] Audit home/agents/go-auth-builder.md against the go templates
  - [ ] tokens: issue the 24h login-* token on API login, admin "profile" token
  - [ ] failed bearer auth lockout (limit.auth_failures), login budget per identifier
  - [ ] config keys: user.registration, session.*, limit.*, not server.users
  - [ ] login response, response-time floor, account enumeration
  - [ ] TOTP, recovery keys, passkeys, password reset and verification flows
  - [ ] routes, error codes, pagination shape, admin and org user management
  - [ ] orgs, custom domains, notification email, profile visibility
- [ ] Audit home/agents/rust-auth-builder.md against the rust templates
- [ ] Audit home/memory/*.md against the templates, one topic at a time
- [ ] Audit the other home/agents and home/skills against the templates
- [ ] Audit home/hooks and home/settings.json against the templates
- [ ] Audit home/CLAUDE.md and home/TEMPLATES/*.md against the templates
