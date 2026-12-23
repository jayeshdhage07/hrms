import { NgModule, provideBrowserGlobalErrorListeners } from '@angular/core';
import { BrowserModule } from '@angular/platform-browser';
import { AppRoutingModule } from './app-routing.module';
import { AppComponent } from './app.component';
import { CoreModule } from './core/core.module';
import { ShellComponent } from './layout/shell/shell.component';
import { SharedModule } from './shared/shared.module';

@NgModule({
  declarations: [AppComponent, ShellComponent],
  imports: [BrowserModule, CoreModule, SharedModule, AppRoutingModule],
  providers: [provideBrowserGlobalErrorListeners()],
  bootstrap: [AppComponent],
})
export class AppModule {}
