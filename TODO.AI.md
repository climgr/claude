# TODO

- [ ] Audit home/agents/go-auth-builder.md against the go templates
  - [ ] tokens: admin "profile" token; admin API routes accept the `adm_` Bearer token (session only today)
  - [ ] login response shape, login budget per identifier, floor on org invite accept
  - [ ] TOTP store and partial sessions (template keeps TOTP outside admins/users), passkeys
  - [ ] routes, error codes, pagination shape, admin and org user management
  - [ ] orgs, custom domains, notification email, profile visibility
- [ ] Audit home/agents/rust-auth-builder.md against the rust templates
  - [ ] same open items as the Go builder; its integration tests need a real project Db and are unverified
- [ ] Audit home/memory/*.md against the templates: cicd, dockerfile, makefile, logging, ui_ux, standards_reference remainder
- [ ] Audit the other home/agents and home/skills against the templates
- [ ] Audit home/hooks and home/settings.json against the templates
- [ ] Audit home/CLAUDE.md and home/TEMPLATES/*.md against the templates
