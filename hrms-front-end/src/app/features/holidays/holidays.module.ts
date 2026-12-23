import { NgModule } from '@angular/core';
import { TimeModule } from '../time/time.module';
import { HolidayRoutingModule } from './holidays-routing.module';

@NgModule({ imports: [TimeModule, HolidayRoutingModule] })
export class HolidayModule {}
