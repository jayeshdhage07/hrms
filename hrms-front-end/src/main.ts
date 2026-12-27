import { isDevMode } from '@angular/core';
import { platformBrowser } from '@angular/platform-browser';
import { AppModule } from './app/app.module';

platformBrowser().bootstrapModule(AppModule)
  .catch((err: unknown) => {
    if (isDevMode()) console.error(err);
  });
