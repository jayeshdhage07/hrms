import { ChangeDetectionStrategy, Component } from '@angular/core';

@Component({
  standalone: false,
  changeDetection: ChangeDetectionStrategy.OnPush,
  template: `
    <section class="panel">
      <p class="eyebrow">403 · Access denied</p>
      <h1>You don't have access to this page</h1>
      <p>Ask your administrator if you need this permission.</p>
      <a matButton="filled" routerLink="/dashboard">Back to dashboard</a>
    </section>`,
})
export class ForbiddenComponent {}
