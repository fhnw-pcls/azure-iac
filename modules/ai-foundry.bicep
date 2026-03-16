/*
================================================================================
AI FOUNDRY MODULE - AZURE AI SERVICES WITH MODEL DEPLOYMENT
================================================================================
Purpose: Deploys Azure AI Foundry account with GPT model for chat applications

Components:
1. AI Foundry Account (AIServices kind)
2. Model Deployment (GPT-4.1-nano with Global Standard)
3. AI Project (isolated project environment)
4. RBAC Role Assignment (access to shared storage for BYOS)

Scalability Features:
- Global Standard SKU: Auto-scales globally across Azure regions
- Multiple model deployments: Can add more models as needed
- Project isolation: Multiple projects can share same account
- BYOS (Bring Your Own Storage): Uses existing storage account

Reliability Features:
- System-Assigned Managed Identity: Secure authentication
- S0 SKU: Production-grade with SLA guarantees
- Custom subdomain: Consistent endpoint URL
- RBAC integration: Fine-grained access control
================================================================================
*/

//============================================================================
// PARAMETERS
//============================================================================

@description('Globally unique name for the Azure AI Foundry account.')
param aiFoundryName string

@description('Name of the AI Project within the Foundry account.')
param aiProjectName string

@description('Azure region for deployment.')
param location string = resourceGroup().location

@description('Name of the shared storage account (for BYOS configuration).')
param storageAccountName string

//============================================================================
// AI FOUNDRY ACCOUNT
//============================================================================

/*
------------------------------------------------------------------------------
AZURE AI FOUNDRY ACCOUNT
------------------------------------------------------------------------------
Unified Azure AI services account providing access to multiple AI capabilities.

Key Features:
- Kind: AIServices (consolidated service replacing individual Cognitive Services)
- SKU: S0 (Standard tier with production SLAs)
- Identity: System-Assigned (automatically managed by Azure)
- Project Management: Enabled for multi-project support
- Public Access: Enabled (can be restricted via network rules)
- Custom Subdomain: Required for identity-based authentication

Use Cases:
- Language understanding (GPT models)
- Speech services
- Vision services
- Decision services

The custom subdomain ensures consistent endpoint URLs and enables
Azure AD authentication instead of API keys.
*/
resource aiFoundry 'Microsoft.CognitiveServices/accounts@2025-06-01' = {
  name: aiFoundryName
  location: location
  sku: {
    name: 'S0'
  }
  kind: 'AIServices'
  identity: {
    type: 'SystemAssigned'
  }
  properties: {
    allowProjectManagement: true
    publicNetworkAccess: 'Enabled'
    disableLocalAuth: false
    customSubDomainName: toLower(replace(aiFoundryName, '_', '-'))
    restore: true
  }
}

//============================================================================
// RBAC - STORAGE ACCOUNT ACCESS
//============================================================================

/*
------------------------------------------------------------------------------
STORAGE BLOB DATA CONTRIBUTOR ROLE ASSIGNMENT
------------------------------------------------------------------------------
Grants the AI Foundry service principal access to the shared storage account.

Purpose:
- BYOS (Bring Your Own Storage): AI Foundry uses customer storage for:
  * Fine-tuning datasets
  * Model artifacts
  * Training logs
  * Custom models

Role: Storage Blob Data Contributor
- Read, write, and delete access to blob containers and data
- Does not include management operations (create/delete containers)

Best Practice:
- Uses managed identity (no credentials to manage)
- Scoped to storage account level
- Auditable via Azure Activity Log
*/
resource storageAccount 'Microsoft.Storage/storageAccounts@2023-05-01' existing = {
  name: storageAccountName
}

resource roleAssignment 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(aiFoundry.id, storageAccount.id, 'Storage Blob Data Contributor')
  scope: storageAccount
  properties: {
    roleDefinitionId: subscriptionResourceId(
      'Microsoft.Authorization/roleDefinitions',
      'ba92f5b4-2d11-453d-a403-e96b0029c9fe' // Storage Blob Data Contributor
    )
    principalId: aiFoundry.identity.principalId
    principalType: 'ServicePrincipal'
  }
}

//============================================================================
// MODEL DEPLOYMENT
//============================================================================

/*
------------------------------------------------------------------------------
GPT MODEL DEPLOYMENT
------------------------------------------------------------------------------
Deploys a specific GPT model with configured capacity and SKU.

Model: gpt-4.1-nano
- Lightweight GPT-4 variant optimized for efficiency
- Lower latency and cost compared to full GPT-4
- Suitable for chat, completion, and function calling

SKU: Global Standard
- Deployment type that scales globally across Azure regions
- Capacity: 1 unit (can be increased for higher throughput)
- Traffic routing: Automatically routed to nearest available region
- Pricing: Pay-per-token with included quota

Scaling Characteristics:
- Auto-scales within capacity allocation
- Add more capacity units for higher concurrent requests
- Global routing provides automatic load distribution

Dependencies:
- Waits for RBAC role assignment to complete
- Ensures AI Foundry has storage access before deployment
*/
resource modelDeployment 'Microsoft.CognitiveServices/accounts/deployments@2023-05-01' = {
  parent: aiFoundry
  name: 'gpt-4.1-nano'
  sku: {
    capacity: 1
    name: 'GlobalStandard'
  }
  properties: {
    model: {
      name: 'gpt-4.1-nano'
      format: 'OpenAI'
    }
  }
  dependsOn: [
    roleAssignment
  ]
}

//============================================================================
// AI PROJECT
//============================================================================

/*
------------------------------------------------------------------------------
AI PROJECT
------------------------------------------------------------------------------
Logical container for organizing AI resources, experiments, and deployments.

Project Benefits:
- Isolation: Separate environments for dev/test/prod
- Access Control: Project-level RBAC permissions
- Resource Organization: Group related models and data
- Multi-tenancy: Multiple teams can have separate projects

Identity:
- System-Assigned: Each project has its own managed identity
- Use case: Project-specific access to data sources

Dependencies:
- Waits for model deployment to complete
- Ensures model is available before project creation
*/
resource aiProject 'Microsoft.CognitiveServices/accounts/projects@2025-06-01' = {
  name: aiProjectName
  parent: aiFoundry
  location: location
  identity: {
    type: 'SystemAssigned'
  }
  properties: {}
  dependsOn: [
    modelDeployment
  ]
}

//============================================================================
// OUTPUTS
//============================================================================

@description('Resource ID of the AI Foundry account')
output aiFoundryId string = aiFoundry.id

@description('Name of the AI Foundry account')
output aiFoundryName string = aiFoundry.name

@description('HTTPS endpoint for AI Foundry API access')
output aiFoundryEndpoint string = 'https://${aiFoundry.properties.customSubDomainName}.services.ai.azure.com/'

@description('Principal ID of the AI Foundry managed identity')
output aiFoundryPrincipalId string = aiFoundry.identity.principalId

@description('Resource ID of the AI Project')
output aiProjectId string = aiProject.id

@description('Name of the deployed model')
output modelDeploymentName string = modelDeployment.name

@description('API key for AI Foundry (use managed identity in production)')
@secure()
output aiFoundryApiKey string = aiFoundry.listKeys().key1
