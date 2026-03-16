/*
================================================================================
GENERIC FUNCTION APP MODULE
================================================================================
Purpose: Reusable template for deploying Azure Function Apps with Flex Consumption

Features:
- Multi-runtime support (Java, Python, Node, .NET, PowerShell)
- Managed Identity authentication (eliminates secrets)
- Blob-based deployment (package uploaded to storage)
- Comprehensive RBAC permissions
- Application Insights integration
- Optional Cosmos DB integration

Scalability Features:
- Flex Consumption Plan: 0-1000 instance auto-scaling
- Per-second billing: Only pay for execution time
- Configurable memory: 2GB-4GB per instance
- Independent scaling per app (separate plans)

Reliability Features:
- User-Assigned Managed Identity: No credential rotation needed
- HTTPS-only with TLS 1.2 minimum
- Comprehensive monitoring via Application Insights
- Automatic retry and error handling by Azure Functions runtime
================================================================================
*/

//============================================================================
// PARAMETERS
//============================================================================

// Location and naming
@description('Azure region for deployment.')
param location string = 'switzerlandnorth'

@description('Unique token for resource naming.')
param resourceToken string

@description('Application name (e.g., eliza, roberta, connecting-worlds).')
param appName string

// Runtime configuration
@description('Function app runtime stack.')
@allowed(['dotnet-isolated', 'python', 'java', 'node', 'powerShell'])
param functionAppRuntime string

@description('Runtime version (e.g., 21 for Java, 3.13 for Python).')
param functionAppRuntimeVersion string

// AI and storage configuration
@description('Name of the deployed AI model (e.g., gpt-4.1-nano).')
param modelDeploymentName string

@description('Shared storage account name for deployment packages.')
param storageAccountName string

@description('Blob service endpoint of the storage account.')
param storageBlobEndpoint string

// Infrastructure references
@description('Resource ID of the App Service Plan for hosting.')
param appServicePlanId string

@description('Application Insights instrumentation key for monitoring.')
param applicationInsightsKey string

// AI Foundry configuration
@description('HTTPS endpoint for AI Foundry API.')
param aiFoundryEndpoint string

@description('API key for authenticating with AI Foundry.')
@secure()
param aiFoundryApiKey string

// Scaling configuration
@description('Maximum number of instances for auto-scaling (1-1000).')
@minValue(1)
@maxValue(1000)
param maximumInstanceCount int = 100

@description('Memory allocation per instance in MB (2048 or 4096).')
@allowed([2048, 4096])
param instanceMemoryMB int = 4096

// Optional Cosmos DB configuration (for connecting-worlds only)
@description('Cosmos DB endpoint (optional, only for apps with persistence).')
param cosmosDbEndpoint string = ''

@description('Cosmos DB database name (optional).')
param cosmosDbDatabaseName string = ''

@description('Cosmos DB container name (optional).')
param cosmosDbContainerName string = ''

@description('Cosmos DB account name (optional).')
param cosmosDbAccountName string = ''

@description('Cosmos DB primary key (optional, prefer managed identity).')
@secure()
param cosmosDbPrimaryKey string = ''

//============================================================================
// VARIABLES
//============================================================================

var functionAppName = 'func-${appName}-${resourceToken}'
var deploymentContainerName = 'app-package-${appName}-${take(resourceToken, 7)}'

// Azure RBAC role definition IDs (built-in roles)
var storageBlobDataOwnerRoleId = 'b7e6dc6d-f1e8-4753-8033-0f276bb0955b'
var storageBlobDataContributorRoleId = 'ba92f5b4-2d11-453d-a403-e96b0029c9fe'
var storageQueueDataContributorId = '974c5e8b-45b9-4653-ba55-5f855dd0fb88'
var storageTableDataContributorId = '0a9a7e1f-b9d0-4cc4-a60d-0319b160aaa3'
var cosmosDbContributorRoleId = 'b24988ac-6180-42a0-ab88-20f7382dd24c'

//============================================================================
// EXISTING RESOURCE REFERENCES
//============================================================================

// Reference to shared storage account
resource storageAccount 'Microsoft.Storage/storageAccounts@2023-05-01' existing = {
  name: storageAccountName
}

// Reference to Cosmos DB account (conditional)
resource cosmosDbAccount 'Microsoft.DocumentDB/databaseAccounts@2024-05-15' existing = if (!empty(cosmosDbAccountName)) {
  name: cosmosDbAccountName
}

//============================================================================
// STORAGE CONTAINER FOR DEPLOYMENT PACKAGE
//============================================================================

/*
------------------------------------------------------------------------------
DEPLOYMENT CONTAINER
------------------------------------------------------------------------------
Blob container for storing the function app deployment package (ZIP file).
- Private access: No public anonymous access
- Used by: Function app deployment system via managed identity
*/
resource deploymentContainer 'Microsoft.Storage/storageAccounts/blobServices/containers@2023-05-01' = {
  name: '${storageAccountName}/default/${deploymentContainerName}'
  properties: {
    publicAccess: 'None'
  }
}

//============================================================================
// MANAGED IDENTITY
//============================================================================

/*
------------------------------------------------------------------------------
USER-ASSIGNED MANAGED IDENTITY
------------------------------------------------------------------------------
Provides identity for the function app to access Azure resources without secrets.

Benefits:
- No credential management or rotation
- RBAC-based access control
- Audit trail of all access
- Can be shared across multiple resources if needed

Used for:
1. Storage account access (deployment, logs, bindings)
2. Cosmos DB access (if enabled)
3. Application Insights authentication
*/
resource userAssignedIdentity 'Microsoft.ManagedIdentity/userAssignedIdentities@2023-01-31' = {
  name: 'uai-${appName}-${resourceToken}'
  location: location
}

//============================================================================
// RBAC ROLE ASSIGNMENTS - STORAGE
//============================================================================

/*
------------------------------------------------------------------------------
BLOB DATA OWNER
------------------------------------------------------------------------------
Highest-level blob permissions for deployment and runtime operations.
Allows: Read, write, delete blobs and containers
*/
resource roleAssignmentBlobDataOwner 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(subscription().id, storageAccount.id, userAssignedIdentity.id, 'BlobDataOwner', appName)
  scope: storageAccount
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', storageBlobDataOwnerRoleId)
    principalId: userAssignedIdentity.properties.principalId
    principalType: 'ServicePrincipal'
  }
}

/*
------------------------------------------------------------------------------
BLOB DATA CONTRIBUTOR
------------------------------------------------------------------------------
Allows read/write access to blob data (redundant with Owner, kept for compatibility).
*/
resource roleAssignmentBlobContributor 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(subscription().id, storageAccount.id, userAssignedIdentity.id, 'BlobContributor', appName)
  scope: storageAccount
  properties: {
    roleDefinitionId: subscriptionResourceId(
      'Microsoft.Authorization/roleDefinitions',
      storageBlobDataContributorRoleId
    )
    principalId: userAssignedIdentity.properties.principalId
    principalType: 'ServicePrincipal'
  }
}

/*
------------------------------------------------------------------------------
QUEUE DATA CONTRIBUTOR
------------------------------------------------------------------------------
Enables Azure Functions queue triggers and output bindings.
*/
resource roleAssignmentQueueContributor 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(subscription().id, storageAccount.id, userAssignedIdentity.id, 'QueueContributor', appName)
  scope: storageAccount
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', storageQueueDataContributorId)
    principalId: userAssignedIdentity.properties.principalId
    principalType: 'ServicePrincipal'
  }
}

/*
------------------------------------------------------------------------------
TABLE DATA CONTRIBUTOR
------------------------------------------------------------------------------
Enables Azure Functions table storage bindings (if used).
*/
resource roleAssignmentTableContributor 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(subscription().id, storageAccount.id, userAssignedIdentity.id, 'TableContributor', appName)
  scope: storageAccount
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', storageTableDataContributorId)
    principalId: userAssignedIdentity.properties.principalId
    principalType: 'ServicePrincipal'
  }
}

//============================================================================
// RBAC ROLE ASSIGNMENT - COSMOS DB (CONDITIONAL)
//============================================================================

/*
------------------------------------------------------------------------------
COSMOS DB DATA CONTRIBUTOR
------------------------------------------------------------------------------
Grants read/write access to Cosmos DB data plane.
Only deployed for apps that require database access (connecting-worlds).
*/
resource cosmosDbRoleAssignmentRbac 'Microsoft.Authorization/roleAssignments@2022-04-01' = if (!empty(cosmosDbAccountName)) {
  name: guid(cosmosDbAccount.id, userAssignedIdentity.id, 'CosmosDBContributor')
  scope: cosmosDbAccount
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', cosmosDbContributorRoleId)
    principalId: userAssignedIdentity.properties.principalId
    principalType: 'ServicePrincipal'
  }
}

//============================================================================
// FUNCTION APP
//============================================================================

/*
------------------------------------------------------------------------------
AZURE FUNCTION APP (FLEX CONSUMPTION)
------------------------------------------------------------------------------
Serverless compute platform for event-driven applications.

Architecture:
- Kind: functionapp,linux (Flex requires Linux)
- Identity: User-Assigned (RBAC-based access)
- Deployment: Blob container (ZIP package)
- Scaling: Automatic based on load

Flex Consumption Benefits:
1. Scale-to-zero: No cost when idle
2. Fast cold start: ~1 second
3. Per-second billing: Pay only for execution
4. High concurrency: Up to 1000 instances
5. Large memory: Up to 4GB per instance
*/
resource functionApp 'Microsoft.Web/sites@2024-04-01' = {
  name: functionAppName
  location: location
  kind: 'functionapp,linux'
  identity: {
    type: 'UserAssigned'
    userAssignedIdentities: {
      '${userAssignedIdentity.id}': {}
    }
  }
  properties: {
    serverFarmId: appServicePlanId
    httpsOnly: true
    siteConfig: {
      minTlsVersion: '1.2'
    }
    functionAppConfig: {
      // Deployment configuration
      deployment: {
        storage: {
          type: 'blobContainer'
          value: '${storageBlobEndpoint}${deploymentContainerName}'
          authentication: {
            type: 'UserAssignedIdentity'
            userAssignedIdentityResourceId: userAssignedIdentity.id
          }
        }
      }
      // Scaling and concurrency
      scaleAndConcurrency: {
        maximumInstanceCount: maximumInstanceCount
        instanceMemoryMB: instanceMemoryMB
      }
      // Runtime configuration
      runtime: {
        name: functionAppRuntime
        version: functionAppRuntimeVersion
      }
    }
  }
  dependsOn: [
    deploymentContainer
  ]
}

//============================================================================
// APPLICATION SETTINGS (ENVIRONMENT VARIABLES)
//============================================================================

/*
------------------------------------------------------------------------------
FUNCTION APP CONFIGURATION
------------------------------------------------------------------------------
Environment variables and connection strings for the function app.

Categories:
1. Storage configuration (via managed identity)
2. Monitoring configuration (Application Insights)
3. Runtime system settings
4. AI Foundry configuration
5. Application-specific settings
6. Cosmos DB configuration (conditional)
*/
resource functionAppConfig 'Microsoft.Web/sites/config@2024-04-01' = {
  parent: functionApp
  name: 'appsettings'
  properties: union(
    {
      // === STORAGE CONFIGURATION ===
      // Uses managed identity instead of connection string
      AzureWebJobsStorage__accountName: storageAccountName
      AzureWebJobsStorage__credential: 'managedidentity'
      AzureWebJobsStorage__clientId: userAssignedIdentity.properties.clientId

      // === MONITORING CONFIGURATION ===
      APPINSIGHTS_INSTRUMENTATIONKEY: applicationInsightsKey
      APPLICATIONINSIGHTS_AUTHENTICATION_STRING: 'ClientId=${userAssignedIdentity.properties.clientId};Authorization=AAD'
      APPLICATIONINSIGHTS_CONNECTION_STRING: 'InstrumentationKey=${applicationInsightsKey}'

      // === FUNCTION RUNTIME SETTINGS ===
      FUNCTIONS_EXTENSION_VERSION: '~4'
      FUNCTIONS_WORKER_RUNTIME: functionAppRuntime

      // === AI FOUNDRY CONFIGURATION ===
      AI_FOUNDRY_ENDPOINT: aiFoundryEndpoint
      AI_FOUNDRY_DEPLOYMENT: modelDeploymentName
      AI_FOUNDRY_API_KEY: aiFoundryApiKey

      // === APPLICATION SETTINGS ===
      APP_NAME: appName
      ENVIRONMENT: 'production'
      WEBSITE_RUN_FROM_PACKAGE: '1'
    },
    // Conditional Cosmos DB settings (only for connecting-worlds)
    !empty(cosmosDbEndpoint)
      ? {
          COSMOSDB_ENDPOINT: cosmosDbEndpoint
          COSMOSDB_KEY: cosmosDbPrimaryKey
          COSMOSDB_DATABASE: cosmosDbDatabaseName
          COSMOSDB_CONTAINER: cosmosDbContainerName
        }
      : {}
  )
}

//============================================================================
// OUTPUTS
//============================================================================

@description('Name of the deployed function app')
output functionAppName string = functionApp.name

@description('Default hostname of the function app')
output functionAppUrl string = functionApp.properties.defaultHostName

@description('Resource ID of the user-assigned managed identity')
output userAssignedIdentityId string = userAssignedIdentity.id

@description('Principal ID of the managed identity (for additional RBAC assignments)')
output userAssignedIdentityPrincipalId string = userAssignedIdentity.properties.principalId

@description('Function app resource ID')
output functionAppId string = functionApp.id
