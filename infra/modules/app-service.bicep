param name string
param location string
param prod bool
param subnetId string
param settings object

resource plan 'Microsoft.Web/serverfarms@2024-11-01' = {
  name: 'asp-${name}'
  location: location
  kind: 'linux'
  sku: prod ? { name: 'P0v3', tier: 'PremiumV3', capacity: 1 } : { name: 'B1', tier: 'Basic', capacity: 1 }
  properties: { reserved: true }
}

var appSettings = [for item in items(settings): { name: item.key, value: string(item.value) }]
var siteConfig = {
  linuxFxVersion: 'DOTNETCORE|10.0'
  alwaysOn: true
  minTlsVersion: '1.2'
  scmMinTlsVersion: '1.2'
  ftpsState: 'Disabled'
  http20Enabled: true
  healthCheckPath: '/api/v1/health'
  appSettings: appSettings
}
var props = {
  serverFarmId: plan.id
  httpsOnly: true
  clientAffinityEnabled: false
  virtualNetworkSubnetId: subnetId
  outboundVnetRouting: { allTraffic: true }
  siteConfig: siteConfig
}
resource api 'Microsoft.Web/sites@2024-11-01' = {
  name: name
  location: location
  kind: 'app,linux'
  identity: { type: 'SystemAssigned' }
  properties: props
}
resource slot 'Microsoft.Web/sites/slots@2024-11-01' = if (prod) {
  parent: api
  name: 'staging'
  location: location
  kind: 'app,linux'
  identity: { type: 'SystemAssigned' }
  properties: union(props, {
    siteConfig: union(siteConfig, {
      ipSecurityRestrictionsDefaultAction: 'Deny'
      ipSecurityRestrictions: [
        {
          name: 'runner'
          action: 'Allow'
          priority: 100
          ipAddress: '${runnerIp}/32'
        }
      ]
    })
  })
}
param runnerIp string
resource scm 'Microsoft.Web/sites/basicPublishingCredentialsPolicies@2024-11-01' = {
  parent: api
  name: 'scm'
  properties: { allow: false }
}
resource ftp 'Microsoft.Web/sites/basicPublishingCredentialsPolicies@2024-11-01' = {
  parent: api
  name: 'ftp'
  properties: { allow: false }
}
resource stagingScm 'Microsoft.Web/sites/slots/basicPublishingCredentialsPolicies@2024-11-01' = if (prod) {
  parent: slot
  name: 'scm'
  properties: { allow: false }
}
resource stagingFtp 'Microsoft.Web/sites/slots/basicPublishingCredentialsPolicies@2024-11-01' = if (prod) {
  parent: slot
  name: 'ftp'
  properties: { allow: false }
}
output principals array = prod ? [api.identity.principalId, slot!.identity.principalId] : [api.identity.principalId]
output backendId string = api.id
