using './main.bicep'

param stage = 'prod'
param adminGroup = readEnvironmentVariable('SQL_ADMIN_GROUP')
param adminId = readEnvironmentVariable('SQL_ADMIN_OBJECT_ID')
param runnerIp = readEnvironmentVariable('DEPLOYMENT_EGRESS_IP')
param budgetContact = readEnvironmentVariable('BUDGET_CONTACT')
param budgetStart = readEnvironmentVariable('BUDGET_START')
param budgetAmount = 13000
