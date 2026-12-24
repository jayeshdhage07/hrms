import { ChangeDetectionStrategy, Component, DestroyRef, inject, input, signal } from '@angular/core';
import { takeUntilDestroyed } from '@angular/core/rxjs-interop';
import { ActivatedRoute } from '@angular/router';
import { AuthService as Auth0Service } from '@auth0/auth0-angular';
import { defer, finalize, map } from 'rxjs';

@Component({
  selector: 'app-auth0-panel',
  standalone: false,
  changeDetection: ChangeDetectionStrategy.OnPush,
  templateUrl: './auth0-panel.component.html',
  styleUrl: './auth0-panel.component.scss',
})
export class Auth0PanelComponent {
  readonly disabled = input(false);
  protected readonly sdk = inject(Auth0Service);
  // Only display known guidance. Provider errors can contain sensitive callback details.
  protected readonly providerError = this.sdk.error$.pipe(map(error =>
    /no connections enabled for the client/i.test(error.message)
      ? 'Auth0 sign-in is unavailable. Ask your administrator to enable a login connection for this application.'
      : 'Auth0 could not complete your request. Try again or use your HRMS account.'
  ));
  protected readonly callback = inject(ActivatedRoute).snapshot.routeConfig?.path === '';
  protected readonly pending = signal(false);
  protected readonly failed = signal(false);
  private readonly destroy = inject(DestroyRef);

  protected redirect(action: 'login' | 'signup' | 'logout') {
    if (this.disabled() || this.pending()) return;
    this.pending.set(true);
    this.failed.set(false);
    defer(() => action === 'logout'
      ? this.sdk.logout({ logoutParams: { returnTo: window.location.origin } })
      : this.sdk.loginWithRedirect({
          appState: { target: '/auth/login' },
          authorizationParams: action === 'signup' ? { screen_hint: 'signup' } : {},
        })
    ).pipe(
      takeUntilDestroyed(this.destroy),
      finalize(() => this.pending.set(false)),
    ).subscribe({ error: () => this.failed.set(true) });
  }
}
