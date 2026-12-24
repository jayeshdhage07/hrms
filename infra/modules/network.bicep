param location string
param name string

resource vnet 'Microsoft.Network/virtualNetworks@2024-05-01' = {
  name: name
  location: location
  properties: {
    addressSpace: { addressPrefixes: ['10.70.0.0/16'] }
  }
}
resource subnet 'Microsoft.Network/virtualNetworks/subnets@2024-05-01' = {
  parent: vnet
  name: 'web'
  properties: {
    addressPrefix: '10.70.1.0/24'
    delegations: [
      {
        name: 'app-service'
        properties: { serviceName: 'Microsoft.Web/serverFarms' }
      }
    ]
    serviceEndpoints: [
      { service: 'Microsoft.Sql' }
      { service: 'Microsoft.Storage' }
      { service: 'Microsoft.KeyVault' }
    ]
  }
}
output subnetId string = subnet.id
