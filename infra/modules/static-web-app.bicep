param name string

// Static assets are global. East Asia is a supported SWA resource location.
resource site 'Microsoft.Web/staticSites@2024-11-01' = {
  name: name
  location: 'eastasia'
  sku: { name: 'Standard', tier: 'Standard' }
  properties: {
    allowConfigFileUpdates: false
    stagingEnvironmentPolicy: 'Disabled'
  }
}
output host string = site.properties.defaultHostname
