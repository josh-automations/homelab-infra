# Adopts the overrides and aliases that existed before this root. Safe to delete
# once applied; keep it only while adopting entries created by hand.
locals {
  existing_hosts = {
    pve     = "77526c89-0878-4470-b68b-d598f74a2464"
    printer = "0f096cfa-7826-4f46-8b4b-04e337eb6ca9"
    docker  = "73757d7b-a144-4ef9-9526-00ca51ebfa7e"
  }
  existing_services = {
    nginx     = "4437d144-0f4a-4bf9-bee2-924e51531ede"
    portainer = "8bb57136-fc7f-47c1-9159-1e8e4d2bd05a"
    backrest  = "59b806ff-210e-44bf-a6d6-bd973c238ad8"
    gitea     = "2d8be1d7-6e7d-461e-a36d-177d5f6e5596"
  }
}

import {
  for_each = local.existing_hosts
  to       = opnsense_unbound_host_override.host[each.key]
  id       = each.value
}

import {
  for_each = local.existing_services
  to       = opnsense_unbound_host_alias.service[each.key]
  id       = each.value
}
