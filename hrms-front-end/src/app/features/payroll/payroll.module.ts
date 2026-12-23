import { NgModule } from '@angular/core';
import { SharedModule } from '../../shared/shared.module';
import { TimeModule } from '../time/time.module';
import { PayListModule } from './pay-list.module';
import { PayrollRoutingModule } from './payroll-routing.module';
import { PaySetupComponent } from './pay-setup.component';
import { PayRunsComponent } from './pay-runs.component';
import { PayNavComponent } from './pay-nav.component';

@NgModule({
  declarations:[PaySetupComponent,PayRunsComponent,PayNavComponent],
  imports:[SharedModule,TimeModule,PayListModule,PayrollRoutingModule]
})
export class PayrollModule {}
