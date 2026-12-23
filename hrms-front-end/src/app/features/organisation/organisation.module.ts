import { NgModule } from '@angular/core';
import { SharedModule } from '../../shared/shared.module';
import { OrganisationRoutingModule } from './organisation-routing.module';
import { OrganisationComponent } from './organisation.component';
import { TimeModule } from '../time/time.module';

@NgModule({
  declarations: [OrganisationComponent],
  imports: [SharedModule, TimeModule, OrganisationRoutingModule],
})
export class OrganisationModule {}
