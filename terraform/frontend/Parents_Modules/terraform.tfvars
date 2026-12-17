# Active generic map-driven Terraform variables for Phase 1 (Frontend).
# Note: *.tfvars is ignored by .gitignore so environment-specific values are not committed.

common_tags = {
  Project     = "nextops"
  Environment = "dev"
  Tier        = "frontend"
  ManagedBy   = "terraform"
  Owner       = "DevOps"
}

frontend_namespace = "nextops-frontend"

rgs = {
  rg1 = {
    name     = "rg-nextops-frontend-dev"
    location = "centralindia"
  }
}

vnets = {
  vnet1 = {
    name          = "vnet-nextops-frontend-dev"
    rg_key        = "rg1"
    address_space = ["10.10.0.0/16"]
  }
}

subnets = {
  snet_aks1 = {
    name             = "snet-aks-nextops-frontend-dev"
    rg_key           = "rg1"
    vnet_key         = "vnet1"
    address_prefixes = ["10.10.0.0/22"]
  }
}

nsgs = {
  nsg_aks1 = {
    name   = "nsg-aks-nextops-frontend-dev"
    rg_key = "rg1"
    security_rules = {
      allow_http = {
        name                       = "AllowHTTPInbound"
        priority                   = 100
        direction                  = "Inbound"
        access                     = "Allow"
        protocol                   = "Tcp"
        destination_port_range     = "80"
        source_address_prefix      = "Internet"
        destination_address_prefix = "*"
      }
      allow_https = {
        name                       = "AllowHTTPSInbound"
        priority                   = 110
        direction                  = "Inbound"
        access                     = "Allow"
        protocol                   = "Tcp"
        destination_port_range     = "443"
        source_address_prefix      = "Internet"
        destination_address_prefix = "*"
      }
      deny_ssh = {
        name                       = "DenySSHInbound"
        priority                   = 4000
        direction                  = "Inbound"
        access                     = "Deny"
        protocol                   = "Tcp"
        destination_port_range     = "22"
        source_address_prefix      = "Internet"
        destination_address_prefix = "*"
      }
      deny_rdp = {
        name                       = "DenyRDPInbound"
        priority                   = 4010
        direction                  = "Inbound"
        access                     = "Deny"
        protocol                   = "Tcp"
        destination_port_range     = "3389"
        source_address_prefix      = "Internet"
        destination_address_prefix = "*"
      }
    }
  }
}

subnet_nsg_associations = {
  assoc_aks1 = {
    subnet_key = "snet_aks1"
    nsg_key    = "nsg_aks1"
  }
}

log_analytics_workspaces = {
  law1 = {
    name              = "law-nextops-frontend-dev"
    rg_key            = "rg1"
    sku               = "PerGB2018"
    retention_in_days = 30
  }
}

acrs = {
  acr1 = {
    name                          = "nextopsfrontenddev"
    rg_key                        = "rg1"
    sku                           = "Standard"
    admin_enabled                 = false
    public_network_access_enabled = true
    append_random_suffix          = true
  }
}

user_assigned_identities = {
  id_aks1 = {
    name   = "id-aks-nextops-frontend-dev"
    rg_key = "rg1"
  }
}

pre_aks_role_assignments = {
  aks1_subnet_network_contributor = {
    scope_type           = "subnet"
    scope_key            = "snet_aks1"
    principal_key        = "id_aks1"
    role_definition_name = "Network Contributor"
    description          = "Allow AKS control plane identity to manage networking in the AKS subnet."
  }
}

aks_clusters = {
  aks1 = {
    name                              = "aks-nextops-frontend-dev"
    rg_key                            = "rg1"
    dns_prefix                        = "aks-nextops-frontend-dev"
    sku_tier                          = "Free" # Use "Standard" in prod for Uptime SLA
    oidc_issuer_enabled               = true
    workload_identity_enabled         = true
    role_based_access_control_enabled = true
    identity_keys                     = ["id_aks1"]
    law_key                           = "law1"
    web_app_routing_enabled           = true
    web_app_routing_dns_zone_ids      = []
    authorized_ip_ranges              = [] # Restrict in prod: ["<YOUR_IP>/32"]
    enable_azure_rbac                 = false

    default_node_pool = {
      name                         = "system"
      vm_size                      = "Standard_D2s_v5"
      auto_scaling_enabled         = true
      node_count                   = 2
      min_count                    = 1
      max_count                    = 3
      subnet_key                   = "snet_aks1"
      os_disk_size_gb              = 64
      os_disk_type                 = "Managed"
      only_critical_addons_enabled = false
      max_surge                    = "10%"
    }

    network_profile = {
      network_plugin      = "azure"
      network_plugin_mode = "overlay"
      network_policy      = "azure"
      load_balancer_sku   = "standard"
      pod_cidr            = "10.244.0.0/16"
      service_cidr        = "172.16.0.0/16"
      dns_service_ip      = "172.16.0.10"
    }
  }
}

post_aks_role_assignments = {
  aks1_acr1_pull = {
    scope_type           = "acr"
    scope_key            = "acr1"
    principal_type       = "aks_kubelet"
    principal_key        = "aks1"
    role_definition_name = "AcrPull"
    description          = "Allow AKS kubelet managed identity to pull images from ACR."
  }
}

diagnostic_settings = {
  diag_acr1 = {
    name                      = "diag-acr-nextops-frontend-dev"
    target_type               = "acr"
    target_key                = "acr1"
    law_key                   = "law1"
    enabled_log_categories    = ["ContainerRegistryRepositoryEvents", "ContainerRegistryLoginEvents"]
    enabled_metric_categories = ["AllMetrics"]
  }
  diag_aks1 = {
    name        = "diag-aks-nextops-frontend-dev"
    target_type = "aks"
    target_key  = "aks1"
    law_key     = "law1"
    enabled_log_categories = [
      "kube-apiserver",
      "kube-controller-manager",
      "kube-scheduler",
      "kube-audit-admin",
      "cluster-autoscaler"
    ]
    enabled_metric_categories = ["AllMetrics"]
  }
}
