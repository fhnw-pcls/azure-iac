/*
================================================================================
COSMOS DB MODULE - NOSQL DATABASE FOR CHAT MESSAGE PERSISTENCE
================================================================================
Purpose: Deploys Azure Cosmos DB for storing chat conversation history

Database Architecture:
- API: NoSQL (Core SQL API)
- Mode: Serverless (auto-scales, pay-per-request)
- Consistency: Session (optimal for chat applications)
- Partitioning: By conversation_id for efficient queries

Scalability Features:
- Serverless: Auto-scales from 0 to 5000 RU/s per partition
- No manual throughput provisioning required
- Pay only for consumed request units and storage
- Can migrate to provisioned throughput if predictable workload emerges

Reliability Features:
- Periodic Backup: Cost-effective backup every 4 hours
- Session Consistency: Strong consistency within session scope
- Automatic indexing: All properties indexed by default
- SLA: 99.99% availability (single region), 99.999% (multi-region)

Expansion Capabilities:
- Multi-region writes: Can enable for active-active setup
- Geo-replication: Add failover regions with one parameter
- Analytical store: Can enable for real-time analytics
================================================================================
*/

//============================================================================
// PARAMETERS
//============================================================================

@description('Primary Azure region for Cosmos DB deployment.')
param location string = 'switzerlandnorth'

@description('Unique token for resource naming.')
param resourceToken string

@description('Cosmos DB account name. Must be globally unique.')
param cosmosDbAccountName string = 'cosmos-${resourceToken}'

@description('Database name within the Cosmos DB account.')
param databaseName string = 'chatdb'

@description('Container name for storing chat messages.')
param messagesContainerName string = 'messages'

@description('Consistency level for read operations. Session recommended for chat apps.')
@allowed(['Eventual', 'ConsistentPrefix', 'Session', 'BoundedStaleness', 'Strong'])
param consistencyLevel string = 'Session'

@description('Enable automatic failover to secondary region (requires multi-region setup).')
param enableAutomaticFailover bool = false

@description('Secondary regions for geo-replication (empty array for single region).')
param secondaryRegions array = []

//============================================================================
// COSMOS DB ACCOUNT
//============================================================================

/*
------------------------------------------------------------------------------
COSMOS DB ACCOUNT (NOSQL API)
------------------------------------------------------------------------------
Global database service with turnkey distribution.

Consistency Levels Explained:
- Strong: Linearizability guarantee (highest latency)
- Bounded Staleness: Reads lag by K versions or T time
- Session: Consistent within client session (recommended)
- Consistent Prefix: Reads never see out-of-order writes
- Eventual: Lowest latency, eventual convergence

Serverless Mode:
- Best for: Unpredictable traffic, dev/test, intermittent workloads
- Limits: 5000 RU/s per partition, 50GB storage per container
- Upgrade path: Can migrate to provisioned throughput
*/
resource cosmosDbAccount 'Microsoft.DocumentDB/databaseAccounts@2024-05-15' = {
  name: cosmosDbAccountName
  location: location
  kind: 'GlobalDocumentDB'
  properties: {
    databaseAccountOfferType: 'Standard'

    // Consistency configuration
    consistencyPolicy: {
      defaultConsistencyLevel: consistencyLevel
      maxIntervalInSeconds: 5 // For Bounded Staleness
      maxStalenessPrefix: 100 // For Bounded Staleness
    }

    // Multi-region configuration
    locations: concat(
      [
        {
          locationName: location
          failoverPriority: 0
          isZoneRedundant: false
        }
      ],
      map(secondaryRegions, (region, i) => {
        locationName: region
        failoverPriority: i + 1
        isZoneRedundant: false
      })
    )

    // Serverless capability
    capabilities: [
      {
        name: 'EnableServerless'
      }
    ]

    // Backup policy - Periodic (cost-effective)
    backupPolicy: {
      type: 'Periodic'
      periodicModeProperties: {
        backupIntervalInMinutes: 240 // 4 hours
        backupRetentionIntervalInHours: 168 // 7 days
      }
    }

    // High availability settings
    enableAutomaticFailover: enableAutomaticFailover
    enableMultipleWriteLocations: false // Single-write for cost optimization

    // Network and security
    publicNetworkAccess: 'Enabled'
    networkAclBypass: 'AzureServices'
    disableKeyBasedMetadataWriteAccess: false
    enableFreeTier: false
  }
}

//============================================================================
// DATABASE
//============================================================================

/*
------------------------------------------------------------------------------
SQL DATABASE
------------------------------------------------------------------------------
Logical container for collections (containers) within Cosmos DB.
In serverless mode, throughput is managed at container level.
*/
resource database 'Microsoft.DocumentDB/databaseAccounts/sqlDatabases@2024-05-15' = {
  parent: cosmosDbAccount
  name: databaseName
  properties: {
    resource: {
      id: databaseName
    }
  }
}

//============================================================================
// CONTAINER
//============================================================================

/*
------------------------------------------------------------------------------
MESSAGES CONTAINER
------------------------------------------------------------------------------
Stores individual chat messages with efficient query patterns.

Partition Key Strategy:
- Key: /conversation_id
- Rationale: All messages in a conversation are co-located
- Benefit: Single-partition queries for conversation history
- Scalability: Each conversation can scale independently

Indexing Policy:
- Mode: Consistent (updates synchronously)
- Automatic: All properties indexed by default
- Excluded: _etag (system property, rarely queried)

Document Schema (recommended):
{
  "id": "msg_123",
  "conversation_id": "conv_456",
  "user_id": "user_789",
  "role": "user|assistant",
  "content": "Hello world",
  "timestamp": "2025-01-15T10:30:00Z",
  "metadata": { ... }
}

Time-to-Live (TTL):
- Value: -1 (disabled)
- Messages persist indefinitely
- Can be changed to enable automatic deletion
*/
resource messagesContainer 'Microsoft.DocumentDB/databaseAccounts/sqlDatabases/containers@2024-05-15' = {
  parent: database
  name: messagesContainerName
  properties: {
    resource: {
      id: messagesContainerName

      // Partition key configuration
      partitionKey: {
        paths: [
          '/conversation_id'
        ]
        kind: 'Hash'
      }

      // Indexing policy
      indexingPolicy: {
        indexingMode: 'consistent'
        automatic: true
        includedPaths: [
          {
            path: '/*' // Index all properties
          }
        ]
        excludedPaths: [
          {
            path: '/"_etag"/?' // Exclude system property
          }
        ]
      }

      // TTL configuration
      defaultTtl: -1 // -1 = disabled, positive value = seconds
    }
  }
}

//============================================================================
// OUTPUTS
//============================================================================

@description('Name of the Cosmos DB account')
output cosmosDbAccountName string = cosmosDbAccount.name

@description('Resource ID of the Cosmos DB account')
output cosmosDbAccountId string = cosmosDbAccount.id

@description('HTTPS endpoint for Cosmos DB access')
output cosmosDbEndpoint string = cosmosDbAccount.properties.documentEndpoint

@description('Primary master key for database access (use managed identity in production)')
@secure()
output cosmosDbPrimaryKey string = cosmosDbAccount.listKeys().primaryMasterKey

@description('Name of the database')
output databaseName string = database.name

@description('Name of the messages container')
output messagesContainerName string = messagesContainer.name

@description('Primary location of the Cosmos DB account')
output primaryLocation string = cosmosDbAccount.location
