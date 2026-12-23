import { NgModule } from '@angular/core';
import { SharedModule } from '../../shared/shared.module';
import { PayListModule } from '../payroll/pay-list.module';
import { PayslipsComponent } from './payslips.component';
import { PayslipsRoutingModule } from './payslips-routing.module';

@NgModule({imports:[SharedModule,PayListModule,PayslipsRoutingModule],declarations:[PayslipsComponent]})
export class PayslipsModule {}
