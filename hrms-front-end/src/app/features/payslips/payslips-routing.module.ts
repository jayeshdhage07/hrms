import { NgModule } from '@angular/core';
import { RouterModule } from '@angular/router';
import { PermissionGuard } from '../../core/auth/guards';
import { PayslipsComponent } from './payslips.component';

@NgModule({imports:[RouterModule.forChild([
  {path:'',component:PayslipsComponent,canActivate:[PermissionGuard],data:{permission:'Payslip.Read'}}
])]})
export class PayslipsRoutingModule {}
