/*
================================================================================
MAIN BICEP TEMPLATE - AZURE INFRASTRUCTURE ORCHESTRATION
================================================================================
Purpose: Orchestrates deployment of a highly available, scalable AI-powered
         chat application infrastructure with three function apps and shared services.

Architecture Overview:
- Shared Infrastructure Layer: Storage, monitoring, compute plans (HA)
- AI Services Layer: Azure AI Foundry with model deployment
- Data Layer: Cosmos DB with serverless, geo-replication ready
- Application Layer: Three function apps with managed identities
- Security: RBAC-based access, no shared keys where possible

Scalability Features:
- Flex Consumption Plan: Auto-scales 0-1000 instances per app
- Cosmos DB Serverless: Auto-scales based on request units
- Multi-app architecture: Independent scaling per workload
- Availability Zones: Ready for zone-redundant deployment

Reliability Features:
- Managed Identities: Eliminates credential management
- Application Insights: Comprehensive observability
- Cosmos DB Continuous Backup: 7-day point-in-time restore
- HTTPS-only communication with TLS 1.2 minimum
================================================================================
*/

//============================================================================
// DEPLOYMENT PARAMETERS
//============================================================================

@description('Primary Azure region for resource deployment. Recommendation: Use regions with Availability Zones for HA.')
param location string = 'switzerlandnorth'

@description('Unique identifier for resource naming. Auto-generated from subscription and location to ensure uniqueness.')
@minLength(3)
param resourceToken string = toLower(uniqueString(subscription().id, location))

@description('Name of the Azure AI Foundry account. Must be globally unique.')
param aiFoundryName string

@description('Name of the AI Project within the Foundry account.')
param aiProjectName string = '${aiFoundryName}-proj'

@description('Maximum instance count for function app auto-scaling. Range: 1-1000 for Flex Consumption.')
@minValue(1)
@maxValue(1000)
param maximumInstanceCount int = 100

@description('Enable Application Insights for distributed tracing and monitoring.')
param enableApplicationInsights bool = true

@description('Enable Availability Zones for storage account (requires region support).')
param enableAvailabilityZones bool = false

@description('Cosmos DB consistency level. Session recommended for chat applications.')
@allowed(['Eventual', 'ConsistentPrefix', 'Session', 'BoundedStaleness', 'Strong'])
param cosmosDbConsistencyLevel string = 'Session'

//============================================================================
// MODULE DEPLOYMENTS
//============================================================================

/*
------------------------------------------------------------------------------
SHARED INFRASTRUCTURE MODULE
------------------------------------------------------------------------------
Deploys foundational resources shared across all applications:
- Storage Account: Used by AI Foundry (BYOS) and function apps
- Application Insights: Centralized monitoring and logging
- Log Analytics Workspace: Log aggregation and retention
- App Service Plans: Flex Consumption plans for independent scaling

Scalability: Storage LRS can be upgraded to ZRS/GZRS for higher availability
Reliability: Monitoring enabled by default, 30-day log retention
*/
module sharedInfra 'modules/shared-infrastructure.bicep' = {
  name: 'shared-infrastructure-deployment'
  params: {
    location: location
    resourceToken: resourceToken
    enableApplicationInsights: enableApplicationInsights
    enableAvailabilityZones: enableAvailabilityZones
  }
}

/*
------------------------------------------------------------------------------
COSMOS DB MODULE - CHAT MESSAGE PERSISTENCE
------------------------------------------------------------------------------
Deploys Cosmos DB NoSQL database for chat history storage:
- Serverless mode: Pay-per-request, auto-scales from 0
- Continuous backup: 7-day point-in-time restore capability
- Session consistency: Optimal for chat applications
- Partition key: conversation_id for efficient query patterns

Scalability: Serverless auto-scales, can upgrade to provisioned throughput
Reliability: Continuous backup, can enable multi-region writes
*/
module cosmosDb 'modules/cosmos-db.bicep' = {
  name: 'cosmos-db-deployment'
  params: {
    location: location
    resourceToken: resourceToken
    consistencyLevel: cosmosDbConsistencyLevel
  }
}

/*
------------------------------------------------------------------------------
AI FOUNDRY MODULE - LANGUAGE MODEL SERVICES
------------------------------------------------------------------------------
Deploys Azure AI Foundry with GPT model:
- AI Foundry Account: Centralized AI services management
- Model Deployment: gpt-4.1-nano with global standard SKU
- AI Project: Isolated project environment
- RBAC Integration: Managed identity access to shared storage

Scalability: Global Standard deployment scales automatically
Reliability: Managed service with built-in redundancy
*/
module aiFoundry 'modules/ai-foundry.bicep' = {
  name: 'ai-foundry-deployment'
  params: {
    aiFoundryName: aiFoundryName
    aiProjectName: aiProjectName
    location: location
    storageAccountName: sharedInfra.outputs.storageAccountName
  }
}

/*
------------------------------------------------------------------------------
FUNCTION APP 1: ELIZA (JAVA)
------------------------------------------------------------------------------
Therapeutic chatbot application using Java runtime.
- Runtime: Java 21 (LTS)
- Memory: 2GB per instance
- Scaling: 0-100 instances
*/
module elizaApp 'modules/function-app.bicep' = {
  name: 'eliza-function-app-deployment'
  params: {
    location: location
    resourceToken: resourceToken
    appName: 'eliza'
    functionAppRuntime: 'java'
    functionAppRuntimeVersion: '21'
    modelDeploymentName: aiFoundry.outputs.modelDeploymentName
    storageAccountName: sharedInfra.outputs.storageAccountName
    storageBlobEndpoint: sharedInfra.outputs.storageBlobEndpoint
    appServicePlanId: sharedInfra.outputs.appServicePlanId
    applicationInsightsKey: sharedInfra.outputs.applicationInsightsKey
    aiFoundryEndpoint: aiFoundry.outputs.aiFoundryEndpoint
    aiFoundryApiKey: aiFoundry.outputs.aiFoundryApiKey
    maximumInstanceCount: maximumInstanceCount
    instanceMemoryMB: 2048
  }
}

/*
------------------------------------------------------------------------------
FUNCTION APP 2: ROBERTA (PYTHON)
------------------------------------------------------------------------------
AI assistant application using Python runtime.
- Runtime: Python 3.13
- Memory: 2GB per instance
- Scaling: 0-100 instances
*/
module robertaApp 'modules/function-app.bicep' = {
  name: 'roberta-function-app-deployment'
  params: {
    location: location
    resourceToken: resourceToken
    appName: 'roberta'
    functionAppRuntime: 'python'
    functionAppRuntimeVersion: '3.13'
    modelDeploymentName: aiFoundry.outputs.modelDeploymentName
    storageAccountName: sharedInfra.outputs.storageAccountName
    storageBlobEndpoint: sharedInfra.outputs.storageBlobEndpoint
    appServicePlanId: sharedInfra.outputs.appServicePlanId2
    applicationInsightsKey: sharedInfra.outputs.applicationInsightsKey
    aiFoundryEndpoint: aiFoundry.outputs.aiFoundryEndpoint
    aiFoundryApiKey: aiFoundry.outputs.aiFoundryApiKey
    maximumInstanceCount: maximumInstanceCount
    instanceMemoryMB: 2048
  }
}

/*
------------------------------------------------------------------------------
FUNCTION APP 3: CONNECTING WORLDS (JAVA)
------------------------------------------------------------------------------
Multi-user chat application with persistent conversation history.
- Runtime: Java 21 (LTS)
- Memory: 2GB per instance
- Scaling: 0-100 instances
- Database: Cosmos DB integration for message persistence
*/
module connectingWorldsApp 'modules/function-app.bicep' = {
  name: 'connecting-worlds-function-app-deployment'
  params: {
    location: location
    resourceToken: resourceToken
    appName: 'connecting-worlds'
    functionAppRuntime: 'java'
    functionAppRuntimeVersion: '21'
    modelDeploymentName: aiFoundry.outputs.modelDeploymentName
    storageAccountName: sharedInfra.outputs.storageAccountName
    storageBlobEndpoint: sharedInfra.outputs.storageBlobEndpoint
    appServicePlanId: sharedInfra.outputs.appServicePlanId3
    applicationInsightsKey: sharedInfra.outputs.applicationInsightsKey
    aiFoundryEndpoint: aiFoundry.outputs.aiFoundryEndpoint
    aiFoundryApiKey: aiFoundry.outputs.aiFoundryApiKey
    maximumInstanceCount: maximumInstanceCount
    instanceMemoryMB: 2048
    cosmosDbEndpoint: cosmosDb.outputs.cosmosDbEndpoint
    cosmosDbPrimaryKey: cosmosDb.outputs.cosmosDbPrimaryKey
    cosmosDbDatabaseName: cosmosDb.outputs.databaseName
    cosmosDbContainerName: cosmosDb.outputs.messagesContainerName
    cosmosDbAccountName: cosmosDb.outputs.cosmosDbAccountName
  }
}

//============================================================================
// DEPLOYMENT OUTPUTS
//============================================================================

// AI Foundry Service Information
@description('Resource ID of the deployed AI Foundry account')
output aiFoundryId string = aiFoundry.outputs.aiFoundryId

@description('Name of the deployed AI Foundry account')
output aiFoundryName string = aiFoundry.outputs.aiFoundryName

@description('HTTPS endpoint for AI Foundry API access')
output aiFoundryEndpoint string = aiFoundry.outputs.aiFoundryEndpoint

@description('Resource ID of the AI Project')
output aiProjectId string = aiFoundry.outputs.aiProjectId

@description('Name of the deployed GPT model')
output modelDeploymentName string = aiFoundry.outputs.modelDeploymentName

// Function App 1: Eliza Outputs
@description('Name of the Eliza function app')
output elizaFunctionAppName string = elizaApp.outputs.functionAppName

@description('Default hostname for Eliza app (format: <name>.azurewebsites.net)')
output elizaFunctionAppUrl string = elizaApp.outputs.functionAppUrl

@description('Managed Identity resource ID for Eliza app')
output elizaIdentityId string = elizaApp.outputs.userAssignedIdentityId

// Function App 2: Roberta Outputs
@description('Name of the Roberta function app')
output robertaFunctionAppName string = robertaApp.outputs.functionAppName

@description('Default hostname for Roberta app (format: <name>.azurewebsites.net)')
output robertaFunctionAppUrl string = robertaApp.outputs.functionAppUrl

@description('Managed Identity resource ID for Roberta app')
output robertaIdentityId string = robertaApp.outputs.userAssignedIdentityId

// Function App 3: Connecting Worlds Outputs
@description('Name of the Connecting Worlds function app')
output connectingWorldsFunctionAppName string = connectingWorldsApp.outputs.functionAppName

@description('Default hostname for Connecting Worlds app (format: <name>.azurewebsites.net)')
output connectingWorldsFunctionAppUrl string = connectingWorldsApp.outputs.functionAppUrl

@description('Managed Identity resource ID for Connecting Worlds app')
output connectingWorldsIdentityId string = connectingWorldsApp.outputs.userAssignedIdentityId

// Shared Infrastructure Outputs
@description('Name of the shared storage account')
output sharedStorageAccountName string = sharedInfra.outputs.storageAccountName

@description('Resource ID of the shared storage account')
output sharedStorageAccountId string = sharedInfra.outputs.storageAccountId

@description('Name of the Application Insights instance')
output applicationInsightsName string = sharedInfra.outputs.applicationInsightsName

@description('Resource ID of the primary App Service Plan')
output appServicePlanId string = sharedInfra.outputs.appServicePlanId

// Cosmos DB Outputs
@description('Name of the Cosmos DB account')
output cosmosDbAccountName string = cosmosDb.outputs.cosmosDbAccountName

@description('HTTPS endpoint for Cosmos DB access')
output cosmosDbEndpoint string = cosmosDb.outputs.cosmosDbEndpoint

@description('Name of the database within Cosmos DB')
output cosmosDbDatabaseName string = cosmosDb.outputs.databaseName

@description('Name of the messages container')
output cosmosDbContainerName string = cosmosDb.outputs.messagesContainerName
