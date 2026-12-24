param name string
param location string
param quarantine bool
param prod bool
param subnetId string
param runnerIp string

resource account 'Microsoft.Storage/storageAccounts@2023-05-01' = {
  name: name
  location: location
  kind: 'StorageV2'
  sku: { name: 'Standard_LRS' }
  properties: {
    accessTier: 'Hot'
    minimumTlsVersion: 'TLS1_2'
    supportsHttpsTrafficOnly: true
    allowSharedKeyAccess: false
    allowBlobPublicAccess: false
    defaultToOAuthAuthentication: true
    networkAcls: {
      defaultAction: 'Deny'
      bypass: 'AzureServices'
      virtualNetworkRules: [{ id: subnetId, action: 'Allow' }]
      ipRules: quarantine ? [] : [{ value: runnerIp, action: 'Allow' }]
    }
  }
}
var days = prod ? 30 : 7
resource service 'Microsoft.Storage/storageAccounts/blobServices@2023-05-01' = {
  parent: account
  name: 'default'
  properties: {
    isVersioningEnabled: !quarantine
    deleteRetentionPolicy: quarantine ? { enabled: false } : { enabled: true, days: days }
    containerDeleteRetentionPolicy: quarantine ? { enabled: false } : { enabled: true, days: days }
  }
}
resource containers 'Microsoft.Storage/storageAccounts/blobServices/containers@2023-05-01' = [for container in (quarantine ? ['incoming'] : ['documents', 'protection', 'configuration']): {
  parent: service
  name: container
  properties: { publicAccess: 'None' }
}]
resource cleanup 'Microsoft.Storage/storageAccounts/managementPolicies@2023-05-01' = {
  parent: account
  name: 'default'
  properties: {
    policy: {
      rules: [
        {
          name: 'expire'
          enabled: true
          type: 'Lifecycle'
          definition: {
            filters: { blobTypes: ['blockBlob'] }
            actions: quarantine ? {
              baseBlob: { delete: { daysAfterModificationGreaterThan: 1 } }
            } : {
              version: { delete: { daysAfterCreationGreaterThan: days } }
            }
          }
        }
      ]
    }
  }
}
resource defender 'Microsoft.Security/defenderForStorageSettings@2022-12-01-preview' = if (quarantine) {
  name: 'current'
  scope: account
  properties: {
    isEnabled: true
    overrideSubscriptionLevelSettings: true
    malwareScanning: {
      onUpload: { isEnabled: true, capGBPerMonth: prod ? 20 : 5 }
    }
  }
}
output endpoint string = account.properties.primaryEndpoints.blob
