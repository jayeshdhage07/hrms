targetScope = 'resourceGroup'

@allowed(['dev', 'prod'])
param stage string
@minLength(1)
param adminGroup string
@minLength(36)
param adminId string
@minLength(7)
param runnerIp string
param budgetContact string
param budgetStart string
@minValue(1)
param budgetAmount int

var location = 'centralindia'
var prod = stage == 'prod'
var suffix = uniqueString(subscription().id, resourceGroup().id, stage)
var label = 'hrms-${stage}-${suffix}'
var app = 'api-${label}'
var site = 'swa-${label}'
var vault = 'kvhrms${stage}${suffix}'
var files = 'sthrms${stage}${suffix}'
var incoming = 'qhrms${stage}${suffix}'
var mail = 'acs-${label}'

module network 'modules/network.bicep' = {
  name: 'network'
  params: { name: 'vnet-${label}', location: location }
}
module data 'modules/sql-database.bicep' = {
  name: 'database'
  params: {
    name: 'sql-${label}'
    location: location
    prod: prod
    adminGroup: adminGroup
    adminId: adminId
    subnetId: network.outputs.subnetId
    runnerIp: runnerIp
  }
}
module web 'modules/static-web-app.bicep' = {
  name: 'frontend'
  params: { name: site }
}
module storage 'modules/storage.bicep' = [for (account,i) in [files,incoming]: {
  name: 'storage-${i}'
  params: {
    name: account
    location: location
    quarantine: i == 1
    subnetId: network.outputs.subnetId
    runnerIp: runnerIp
    prod: prod
  }
}]
module keys 'modules/key-vault.bicep' = {
  name: 'keys'
  params: { name: vault, location: location, runnerIp: runnerIp, subnetId: network.outputs.subnetId }
}
module email 'modules/email.bicep' = {
  name: 'email'
  params: { name: mail }
}
module insights 'modules/monitoring.bicep' = {
  name: 'monitoring'
  params: { name: label, location: location }
}
module budget 'modules/budget.bicep' = {
  name: 'budget'
  params: { name: label, amount: budgetAmount, email: budgetContact, startDate: budgetStart }
}
module backend 'modules/app-service.bicep' = {
  name: 'backend'
  params: {
    name: app
    location: location
    prod: prod
    runnerIp: runnerIp
    subnetId: network.outputs.subnetId
    settings: {
      ASPNETCORE_ENVIRONMENT: 'Production'
      WEBSITE_RUN_FROM_PACKAGE: '1'
      WEBSITE_SWAP_WARMUP_PING_PATH: '/api/v1/ready'
      WEBSITE_SWAP_WARMUP_PING_STATUSES: '200'
      ASPNETCORE_FORWARDEDHEADERS_ENABLED: 'false'
      AllowedHosts: '${app}.azurewebsites.net;${app}-staging.azurewebsites.net;${web.outputs.host};localhost'
      Auth__Origin: 'https://${web.outputs.host}'
      Auth__SigningKey: '@Microsoft.KeyVault(SecretUri=${keys.outputs.vaultUri}secrets/hrms-signing)'
      Payroll__Tan: '@Microsoft.KeyVault(SecretUri=${keys.outputs.vaultUri}secrets/hrms-tan)'
      Logging__LogLevel__Azure: 'Warning'
      Pii__VaultUri: keys.outputs.vaultUri
      Cloud__Storage: storage[0].outputs.endpoint
      Cloud__Quarantine: storage[1].outputs.endpoint
      Cloud__MailEndpoint: email.outputs.endpoint
      Cloud__App: label
      Mail__From: email.outputs.sender
      Mail__QueueDirectory: '/home/data/hrms/reset-mail'
      ConnectionStrings__Hrms: 'Server=tcp:${data.outputs.fqdn},1433;Initial Catalog=${data.outputs.database};Authentication=Active Directory Managed Identity;Encrypt=True;TrustServerCertificate=False;Connection Timeout=15;'
      APPLICATIONINSIGHTS_CONNECTION_STRING: insights.outputs.connection
    }
  }
}
resource frontend 'Microsoft.Web/staticSites@2024-11-01' existing = { name: site }
resource linked 'Microsoft.Web/staticSites/linkedBackends@2024-11-01' = {
  parent: frontend
  name: app
  properties: { backendResourceId: backend.outputs.backendId, region: location }
}

resource tagsReader 'Microsoft.Authorization/roleDefinitions@2022-04-01' = {
  name: guid(resourceGroup().id,'scan-tag-reader')
  properties: {
    roleName: '${label} read scan results'
    type: 'CustomRole'
    assignableScopes: [resourceGroup().id]
    permissions: [
      { dataActions: ['Microsoft.Storage/storageAccounts/blobServices/containers/blobs/tags/read'] }
    ]
  }
}
resource mailSender 'Microsoft.Authorization/roleDefinitions@2022-04-01' = {
  name: guid(resourceGroup().id,'mail-sender')
  properties: {
    roleName: '${label} email sender'
    type: 'CustomRole'
    assignableScopes: [resourceGroup().id]
    permissions: [
      {
        actions: [
          'Microsoft.Communication/CommunicationServices/Read'
          'Microsoft.Communication/CommunicationServices/Write'
          'Microsoft.Communication/EmailServices/Write'
        ]
      }
    ]
  }
}
module access 'modules/identity.bicep' = [for i in range(0, prod ? 2 : 1): {
  name: 'runtime-access-${i}'
  params: {
    principal: backend.outputs.principals[i]
    vault: vault
    files: files
    incoming: incoming
    insights: insights.outputs.component
    mail: mail
    tagRole: tagsReader.id
    emailRole: mailSender.id
  }
}]

output apiName string = app
output appPrincipals array = backend.outputs.principals
output vaultName string = vault
output storageName string = files
output staticName string = site
output origin string = 'https://${web.outputs.host}'
output sqlHost string = data.outputs.fqdn
output database string = data.outputs.database
