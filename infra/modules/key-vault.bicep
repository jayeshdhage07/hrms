param name string
param location string
param runnerIp string
param subnetId string
resource vault 'Microsoft.KeyVault/vaults@2023-07-01' = {
  name: name
  location: location
  properties: {
    tenantId: tenant().tenantId
    sku: { family: 'A', name: 'standard' }
    enableRbacAuthorization: true
    enableSoftDelete: true
    softDeleteRetentionInDays: 90
    enablePurgeProtection: true
    networkAcls: {
      defaultAction: 'Deny'
      bypass: 'AzureServices'
      ipRules: [{ value: runnerIp }]
      virtualNetworkRules: [{ id: subnetId }]
    }
  }
}
resource wrap 'Microsoft.KeyVault/vaults/keys@2023-07-01' = {
  parent: vault
  name: 'hrms-protection'
  properties: {
    kty: 'RSA'
    keySize: 3072
    keyOps: ['wrapKey', 'unwrapKey']
  }
}
output vaultUri string = vault.properties.vaultUri
