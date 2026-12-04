terraform {
  backend "local" {
    path = "terraform.tfstate"
  }
}

module "sa" {
  source              = "../.."
  name                = "stwriteonce"
  resource_group_name = "my-resource-group"
  location            = "switzerlandnorth"

  data_protection_settings = {
    point_in_time_restore_days = -1
  }

  containers = {
    "activity-records" = {
      immutability = {
        period_in_days = 3650
      }
    }
  }
}
