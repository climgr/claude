# TODO

- [ ] Audit home/agents/go-auth-builder.md against the go templates
  - [ ] TOTP store and partial sessions (template keeps TOTP outside admins/users), passkeys
  - [ ] routes (template paths for reset, verify and invite links), pagination shape, admin and org user management
  - [ ] orgs, custom domains, notification email, profile visibility
- [ ] Audit home/agents/rust-auth-builder.md against the rust templates
  - [ ] same open items as the Go builder; its integration tests need a real project Db and are unverified
