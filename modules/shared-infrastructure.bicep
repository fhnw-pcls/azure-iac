/*
================================================================================
SHARED INFRASTRUCTURE MODULE
================================================================================
Purpose: Deploys foundational resources shared across all applications

Resources Created:
1. Storage Account - Used by AI Foundry (BYOS) and Function Apps
2. Application Insights - Centralized application monitoring
3. Log Analytics Workspace - Log aggregation (cost-optimized)
4. App Service Plans (3x) - Flex Consumption for independent scaling

Scalability Features:
- Storage: Can be upgraded from LRS to ZRS/GZRS for multi-zone redundancy
- App Service Plans: Flex Consumption scales 0-1000 instances per app
- Monitoring: Distributed tracing across all services

Reliability Features:
- TLS 1.2 minimum for all connections
- Default log retention for cost optimization
- Azure Services bypass for storage network ACLs
- Encryption at rest enabled by default
================================================================================
*/

//============================================================================
// PARAMETERS
//============================================================================

@description('Azure region for resource deployment. Choose regions with AZ support for higher availability.')
param location string = 'switzerlandnorth'

@description('Unique token for resource naming. Generated from subscription ID and location.')
param resourceToken string

@description('Enable Application Insights and Log Analytics for monitoring.')
param enableApplicationInsights bool = true

@description('Enable Zone-Redundant Storage (ZRS) for higher availability. Requires region support.')
param enableAvailabilityZones bool = false

//============================================================================
// VARIABLES
//============================================================================

// Storage SKU selection based on availability zone preference
var storageSku = enableAvailabilityZones ? 'Standard_ZRS' : 'Standard_LRS'

//============================================================================
// MONITORING RESOURCES
//============================================================================

/*
------------------------------------------------------------------------------
LOG ANALYTICS WORKSPACE
------------------------------------------------------------------------------
Centralized log storage for all Application Insights data.
- Retention: Default (cost-optimized)
- Pricing: Pay-per-GB ingested (500MB/day free tier)
- Query Language: KQL (Kusto Query Language)
*/
resource logAnalytics 'Microsoft.OperationalInsights/workspaces@2023-09-01' = if (enableApplicationInsights) {
  name: 'log-${resourceToken}'
  location: location
  properties: {
    features: {
      searchVersion: 1
      legacy: 0
      enableLogAccessUsingOnlyResourcePermissions: true
    }
    sku: {
      name: 'PerGB2018'
    }
    publicNetworkAccessForIngestion: 'Enabled'
    publicNetworkAccessForQuery: 'Enabled'
  }
}

/*
------------------------------------------------------------------------------
APPLICATION INSIGHTS
------------------------------------------------------------------------------
Application Performance Management (APM) service for distributed tracing.
- Auto-instrumentation for Azure Functions
- Distributed tracing across all services
- Custom metrics and events support
- Integration with Log Analytics for advanced queries
*/
resource applicationInsights 'Microsoft.Insights/components@2020-02-02' = if (enableApplicationInsights) {
  name: 'appi-${resourceToken}'
  location: location
  kind: 'web'
  properties: {
    Application_Type: 'web'
    WorkspaceResourceId: enableApplicationInsights ? logAnalytics.id : null
    DisableLocalAuth: true // Enforces AAD authentication only
    publicNetworkAccessForIngestion: 'Enabled'
    publicNetworkAccessForQuery: 'Enabled'
  }
}

//============================================================================
// STORAGE RESOURCES
//============================================================================

/*
------------------------------------------------------------------------------
SHARED STORAGE ACCOUNT
------------------------------------------------------------------------------
Multi-purpose storage account used by:
1. AI Foundry (BYOS - Bring Your Own Storage)
2. Function Apps (deployment packages, logs, bindings)
3. Application state and temporary data

Storage Features:
- Hot tier: Optimized for frequent access
- TLS 1.2 minimum: Secure transport enforced
- Shared Key Access: Enabled (required for AI Foundry BYOS)
- Public Network Access: Enabled (required for Function Apps)
- Encryption: Microsoft-managed keys by default

High Availability Options:
- LRS (default): 3 copies in single datacenter (11 nines durability)
- ZRS (optional): 3 copies across availability zones (12 nines durability)
- Can be upgraded to GZRS for geo-redundancy
*/
resource storage 'Microsoft.Storage/storageAccounts@2023-05-01' = {
  name: 'sta${resourceToken}'
  location: location
  kind: 'StorageV2'
  sku: {
    name: storageSku
  }
  properties: {
    accessTier: 'Hot'
    allowBlobPublicAccess: false
    allowSharedKeyAccess: true // Required for AI Foundry BYOS
    dnsEndpointType: 'Standard'
    minimumTlsVersion: 'TLS1_2'
    networkAcls: {
      bypass: 'AzureServices'
      defaultAction: 'Allow'
      ipRules: []
      virtualNetworkRules: []
    }
    publicNetworkAccess: 'Enabled'
    supportsHttpsTrafficOnly: true
    encryption: {
      services: {
        blob: {
          enabled: true
          keyType: 'Account'
        }
        file: {
          enabled: true
          keyType: 'Account'
        }
      }
      keySource: 'Microsoft.Storage'
    }
    allowCrossTenantReplication: false
    defaultToOAuthAuthentication: false
  }

  // Blob service configuration
  resource blobServices 'blobServices' = {
    name: 'default'
    properties: {
      // No retention policies to minimize costs
    }
  }
}

//============================================================================
// COMPUTE RESOURCES (APP SERVICE PLANS)
//============================================================================

/*
------------------------------------------------------------------------------
APP SERVICE PLAN 1 - ELIZA FUNCTION APP
------------------------------------------------------------------------------
Flex Consumption Plan Features:
- Scale-to-zero: No cost when idle
- Fast cold start: ~1 second
- Per-second billing: Pay only for execution time
- Auto-scaling: 0-1000 instances based on load
- Linux-based: Required for Flex Consumption
*/
resource appServicePlan 'Microsoft.Web/serverfarms@2024-04-01' = {
  name: 'plan-${resourceToken}'
  location: location
  kind: 'functionapp'
  sku: {
    tier: 'FlexConsumption'
    name: 'FC1'
  }
  properties: {
    reserved: true // Linux
  }
}

/*
------------------------------------------------------------------------------
APP SERVICE PLAN 2 - ROBERTA FUNCTION APP
------------------------------------------------------------------------------
Separate plan for independent scaling and isolation from Eliza workload.
*/
resource appServicePlan2 'Microsoft.Web/serverfarms@2024-04-01' = {
  name: 'plan-${resourceToken}-2'
  location: location
  kind: 'functionapp'
  sku: {
    tier: 'FlexConsumption'
    name: 'FC1'
  }
  properties: {
    reserved: true
  }
}

/*
------------------------------------------------------------------------------
APP SERVICE PLAN 3 - CONNECTING WORLDS FUNCTION APP
------------------------------------------------------------------------------
Separate plan for independent scaling and isolation from other workloads.
*/
resource appServicePlan3 'Microsoft.Web/serverfarms@2024-04-01' = {
  name: 'plan-${resourceToken}-3'
  location: location
  kind: 'functionapp'
  sku: {
    tier: 'FlexConsumption'
    name: 'FC1'
  }
  properties: {
    reserved: true
  }
}

//============================================================================
// OUTPUTS
//============================================================================

// Storage Account Outputs
@description('Name of the shared storage account')
output storageAccountName string = storage.name

@description('Resource ID of the shared storage account')
output storageAccountId string = storage.id

@description('Blob service endpoint URL')
output storageBlobEndpoint string = storage.properties.primaryEndpoints.blob

// App Service Plan Outputs
@description('Resource ID of App Service Plan 1 (Eliza)')
output appServicePlanId string = appServicePlan.id

@description('Resource ID of App Service Plan 2 (Roberta)')
output appServicePlanId2 string = appServicePlan2.id

@description('Resource ID of App Service Plan 3 (Connecting Worlds)')
output appServicePlanId3 string = appServicePlan3.id

// Monitoring Outputs
@description('Application Insights instrumentation key (empty if monitoring disabled)')
@secure()
output applicationInsightsKey string = enableApplicationInsights
  ? applicationInsights!.properties.InstrumentationKey
  : ''

@description('Name of Application Insights instance')
output applicationInsightsName string = enableApplicationInsights ? applicationInsights.name : ''

@description('Resource ID of Log Analytics workspace')
output logAnalyticsId string = enableApplicationInsights ? logAnalytics.id : ''
