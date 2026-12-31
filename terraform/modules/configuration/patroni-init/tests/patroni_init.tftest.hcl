mock_provider "postgresql" {}

variables {
  users = {
    app_user = {
      password = "example-not-a-real-password"
      login    = true
    }
  }
}

run "uses_write_only_password_and_excludes_password_from_output" {
  command = plan

  assert {
    condition     = postgresql_role.users["app_user"].password_wo_version == "1"
    error_message = "postgresql_role.users must configure password_wo_version."
  }

  assert {
    condition     = !contains(keys(output.users["app_user"]), "password")
    error_message = "output.users must exclude password."
  }

  assert {
    condition     = !contains(keys(output.users["app_user"]), "password_wo")
    error_message = "output.users must exclude password_wo."
  }
}
