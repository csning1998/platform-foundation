
locals {
  default_corefile = <<EOT
.:53 {
    errors
    health {
      lameduck 5s
    }
    ready
    log . {
      class error
    }
    kubernetes ${var.dns_config.cluster_domain} in-addr.arpa ip6.arpa {
      pods insecure
      fallthrough in-addr.arpa ip6.arpa
    }
    hosts {
      %{for ip, host in var.dns_config.hosts~}
      ${ip} ${host}
      %{endfor~}
      fallthrough
    }
    prometheus :9153
    forward . /etc/resolv.conf
    cache 30
    loop
    reload
    loadbalance
}
EOT

  final_corefile = var.dns_config.custom_corefile != null ? var.dns_config.custom_corefile : local.default_corefile
}
