locals {
  catalog = yamldecode(file("${path.module}/../catalog/services.yaml"))
}

resource "opnsense_unbound_host_override" "host" {
  for_each = local.catalog.hosts

  hostname = each.key
  domain   = local.catalog.domain
  type     = "A"
  server   = each.value
}

# Each service resolves to the host that serves it (NPM routes by hostname there).
resource "opnsense_unbound_host_alias" "service" {
  for_each = local.catalog.services

  override = opnsense_unbound_host_override.host[each.value].id
  hostname = each.key
  domain   = local.catalog.domain
}
