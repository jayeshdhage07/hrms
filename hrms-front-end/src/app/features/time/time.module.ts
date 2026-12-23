import { NgModule } from '@angular/core';
import { RouterModule } from '@angular/router';
import { SharedModule } from '../../shared/shared.module';
import { TimePageComponent } from './time-page.component';
import { TimeEditorComponent } from './time-editor.component';
import { TimeLookupComponent } from './lookup.component';
import { ImportComponent } from './import.component';

@NgModule({
  declarations: [TimePageComponent,TimeEditorComponent,TimeLookupComponent,ImportComponent],
  imports: [SharedModule, RouterModule],
  exports: [TimePageComponent,TimeLookupComponent],
})
export class TimeModule {}
