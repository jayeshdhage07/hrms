param name string
resource email 'Microsoft.Communication/emailServices@2023-03-31' = {
  name: 'mail-${name}'
  location: 'global'
  properties: { dataLocation: 'India' }
}
resource domain 'Microsoft.Communication/emailServices/domains@2023-03-31' = {
  parent: email
  name: 'AzureManagedDomain'
  location: 'global'
  properties: { domainManagement: 'AzureManaged' }
}
resource acs 'Microsoft.Communication/communicationServices@2025-05-01' = {
  name: name
  location: 'global'
  properties: {
    dataLocation: 'India'
    linkedDomains: [domain.id]
    disableLocalAuth: true
  }
}
output endpoint string = 'https://${acs.properties.hostName}'
output sender string = 'DoNotReply@${domain.properties.fromSenderDomain}'
