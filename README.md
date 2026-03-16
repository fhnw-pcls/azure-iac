# Azure-IaC

**Wir haben ein zusätzliches Repo erstell _migration_ welches Bash-Skripte beinhaltet für:**

- **Deploy AWS**
- **Deploy Azure**
- **Deploy DNS-Record auf Azure**
- **Migrate DNS**
- **Migrate DB**

Infrastructure as Code für Azure Function Apps mit Bicep.

## Deployment Architecture

### Module Dependency Graph

```
main.bicep
├── shared-infrastructure.bicep
│   ├── Storage Account
│   ├── Application Insights
│   ├── Log Analytics
│   └── App Service Plans (3x)
│
├── cosmos-db.bicep
│   ├── Cosmos DB Account
│   ├── Database
│   └── Container
│
├── ai-foundry.bicep
│   ├── AI Foundry Account
│   ├── Role Assignment (Storage)
│   ├── Model Deployment
│   └── AI Project
│
├── function-app.bicep (Eliza)
│   ├── User-Assigned Identity
│   ├── RBAC Role Assignments
│   ├── Deployment Container
│   ├── Function App
│   └── App Settings
│
├── function-app.bicep (Roberta)
│   └── [Same as Eliza]
│
└── function-app.bicep (Connecting Worlds)
    ├── [Same as Eliza]
    └── + Cosmos DB RBAC
```

## Deployment

### Python Function App

Mit Parameter-File:

```bash
az deployment group create \
  --resource-group hs25-group08-pcls \
  --template-file ./bicep/function-app.bicep \
  --parameters @bicep/parameters.json
```

## Testen

Function Apps auflisten:

```bash
az functionapp list --resource-group hs25-group08-pcls --output table
```

---

## Overview

This infrastructure deploys a highly scalable, reliable chat application platform powered by Azure AI services. The system consists of three independent chat applications (Eliza, Roberta, and Connecting Worlds) with shared infrastructure for cost optimization and centralized management.

### Key Characteristics

- **Architecture Pattern**: Microservices with shared services layer
- **Deployment Model**: Infrastructure as Code (Bicep)
- **Compute Model**: Serverless (Azure Functions Flex Consumption)
- **Data Model**: NoSQL (Cosmos DB Serverless)
- **AI Model**: Azure AI Foundry with GPT-4.1-nano

---

## Infrastructure Components

### 1. Shared Infrastructure Layer

**Module**: `shared-infrastructure.bicep`

Components:

- **Storage Account**: Shared storage for AI Foundry and function apps
  - Purpose: Deployment packages, logs, AI Foundry BYOS
  - Redundancy: LRS (upgradeable to ZRS/GZRS)
- **Application Insights**: Centralized APM

  - Purpose: Distributed tracing, custom metrics, alerts
  - Integration: All function apps and services

- **Log Analytics Workspace**: Log aggregation

  - Purpose: Long-term log storage, advanced queries
  - Retention: 30 days (configurable)

- **App Service Plans (3x)**: Compute hosts
  - SKU: Flex Consumption (Linux)
  - Isolation: One plan per app for independent scaling

### 2. Data Layer

**Module**: `cosmos-db.bicep`

Components:

- **Cosmos DB Account**: NoSQL database service

  - API: Core (SQL)
  - Mode: Serverless
  - Consistency: Session

- **Database**: Logical container
  - Name: `chatdb`
- **Container**: Message storage
  - Name: `messages`
  - Partition Key: `/conversation_id`
  - Indexing: Automatic on all properties

### 3. AI Services Layer

**Module**: `ai-foundry.bicep`

Components:

- **AI Foundry Account**: Unified AI services

  - Kind: AIServices
  - SKU: S0 (Standard)

- **Model Deployment**: GPT model

  - Model: gpt-4.1-nano
  - SKU: Global Standard
  - Capacity: 1 unit

- **AI Project**: Isolated project environment
  - Purpose: Resource organization, access control

### 4. Application Layer

**Module**: `function-app.bicep` (3 instances)

Applications:

1. **Eliza**: Therapeutic chatbot (Java 21)
2. **Roberta**: AI assistant (Python 3.13)
3. **Connecting Worlds**: Multi-user chat (Java 21 + Cosmos DB)

---

## Security Model

### Identity & Access Management

**Managed Identities**:

- System-Assigned: AI Foundry, AI Project
- User-Assigned: Function Apps (3x)

**RBAC Roles Applied**:
| Principal | Scope | Role | Purpose |
|-----------|-------|------|---------|
| AI Foundry Identity | Storage Account | Blob Data Contributor | BYOS access |
| Function App Identity | Storage Account | Blob Data Owner | Deployment & runtime |
| Function App Identity | Storage Account | Queue Data Contributor | Queue bindings |
| Function App Identity | Storage Account | Table Data Contributor | Table bindings |
| Connecting Worlds Identity | Cosmos DB | Cosmos DB Contributor | Data access |

---
