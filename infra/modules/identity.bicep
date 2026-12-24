param principal string
param vault string
param files string
param incoming string
param insights string
param mail string
param emailRole string
param tagRole string
resource secrets 'Microsoft.KeyVault/vaults@2023-07-01' existing = { name: vault }
resource docs 'Microsoft.Storage/storageAccounts@2023-05-01' existing = { name: files }
resource scan 'Microsoft.Storage/storageAccounts@2023-05-01' existing = { name: incoming }
resource monitor 'Microsoft.Insights/components@2020-02-02' existing = { name: insights }
resource acs 'Microsoft.Communication/communicationServices@2023-03-31' existing = { name: mail }

var who = { principalId: principal, principalType: 'ServicePrincipal' }
resource keyAccess 'Microsoft.Authorization/roleAssignments@2022-04-01' = [for role in [
  '4633458b-17de-408a-b874-0445c86b69e6' // Key Vault Secrets User
  'e147488a-f6f5-4113-8e2d-b22465e65bf6' // Key Vault Crypto Service Encryption User
]: {
  scope: secrets
  name: guid(secrets.id, principal, role)
  properties: union(who, { roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', role) })
}]
resource containers 'Microsoft.Storage/storageAccounts/blobServices/containers@2023-05-01' existing = [for c in ['documents','protection','configuration']: {
  name: '${docs.name}/default/${c}'
}]
var dataWriter = subscriptionResourceId('Microsoft.Authorization/roleDefinitions','ba92f5b4-2d11-453d-a403-e96b0029c9fe')
var dataReader = subscriptionResourceId('Microsoft.Authorization/roleDefinitions','2a2b9908-6ea1-4ae2-8e65-a410df84e7d1')
resource storageAccess 'Microsoft.Authorization/roleAssignments@2022-04-01' = [for (role,i) in [dataWriter,dataWriter,dataReader]: {
  scope: containers[i]
  name: guid(containers[i].id, principal, role)
  properties: union(who, { roleDefinitionId: role })
}]
resource incomingContainer 'Microsoft.Storage/storageAccounts/blobServices/containers@2023-05-01' existing = {
  name: '${scan.name}/default/incoming'
}
resource scans 'Microsoft.Authorization/roleAssignments@2022-04-01' = [for role in [dataWriter,tagRole]: {
  scope: incomingContainer
  name: guid(incomingContainer.id, principal, role)
  properties: union(who, { roleDefinitionId: role })
}]
resource metrics 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(monitor.id, principal, 'metrics')
  scope: monitor
  properties: union(who, { roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions','3913510d-42f4-4e42-8a64-420c390055eb') })
}
resource sender 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(acs.id, principal, emailRole)
  scope: acs
  properties: union(who, { roleDefinitionId: emailRole })
}
