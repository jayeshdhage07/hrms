param name string
param location string
param prod bool
param adminGroup string
param adminId string
param subnetId string
param runnerIp string

resource server 'Microsoft.Sql/servers@2023-08-01' = {
  name: name
  location: location
  properties: {
    version: '12.0'
    minimalTlsVersion: '1.2'
    publicNetworkAccess: 'Enabled'
    administrators: {
      administratorType: 'ActiveDirectory'
      azureADOnlyAuthentication: true
      login: adminGroup
      sid: adminId
      tenantId: tenant().tenantId
      principalType: 'Group'
    }
  }
}
resource web 'Microsoft.Sql/servers/virtualNetworkRules@2023-08-01' = {
  parent: server
  name: 'app-service'
  properties: { virtualNetworkSubnetId: subnetId }
}
resource migrations 'Microsoft.Sql/servers/firewallRules@2023-08-01' = {
  parent: server
  name: 'deployment-runner'
  properties: {
    startIpAddress: runnerIp
    endIpAddress: runnerIp
  }
}
resource db 'Microsoft.Sql/servers/databases@2023-08-01' = {
  parent: server
  name: prod ? 'HRMS_Prod' : 'HRMS_Dev'
  location: location
  sku: prod ? { name: 'S1', tier: 'Standard' } : { name: 'Basic', tier: 'Basic' }
  properties: {
    requestedBackupStorageRedundancy: prod ? 'Zone' : 'Local'
    isLedgerOn: false
  }
}
resource retention 'Microsoft.Sql/servers/databases/backupShortTermRetentionPolicies@2023-08-01' = {
  parent: db
  name: 'default'
  properties: { retentionDays: prod ? 35 : 7 }
}
output fqdn string = server.properties.fullyQualifiedDomainName
output database string = db.name
