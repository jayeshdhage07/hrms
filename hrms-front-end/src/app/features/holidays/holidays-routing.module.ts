import { NgModule } from '@angular/core';
import { RouterModule } from '@angular/router';
import { PermissionGuard } from '../../core/auth/guards';
import { TimePageComponent } from '../time/time-page.component';

@NgModule({
  imports: [RouterModule.forChild([
    { path: '', component: TimePageComponent, canActivate: [PermissionGuard], data: { permission: 'Holiday.Read', page: 'holidays/' } },
    { path: 'dates', component: TimePageComponent, canActivate: [PermissionGuard], data: { permission: 'Holiday.Read', page: 'holidays/dates' } },
  ])],
  exports: [RouterModule],
})
export class HolidayRoutingModule {}
