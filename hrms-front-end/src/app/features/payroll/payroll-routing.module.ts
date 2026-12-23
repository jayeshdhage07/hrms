import { NgModule } from '@angular/core';
import { RouterModule } from '@angular/router';
import { PermissionGuard } from '../../core/auth/guards';
import { PaySetupComponent } from './pay-setup.component';
import { PayRunsComponent } from './pay-runs.component';

@NgModule({imports:[RouterModule.forChild([
  {path:'',redirectTo:'runs',pathMatch:'full'},
  {path:'components',component:PaySetupComponent,canActivate:[PermissionGuard],data:{permission:'Payroll.Configure',page:'components'}},
  {path:'structures',component:PaySetupComponent,canActivate:[PermissionGuard],data:{permission:'Payroll.Configure',page:'structures'}},
  {path:'salaries',component:PaySetupComponent,canActivate:[PermissionGuard],data:{permission:'Salary.Manage',page:'salaries'}},
  {path:'declarations',component:PaySetupComponent,canActivate:[PermissionGuard],data:{permission:'Tax.Read',page:'declarations'}},
  {path:'runs',component:PayRunsComponent,canActivate:[PermissionGuard],data:{permission:'Payroll.Read',page:'runs'}},
])],exports:[RouterModule]})
export class PayrollRoutingModule {}
