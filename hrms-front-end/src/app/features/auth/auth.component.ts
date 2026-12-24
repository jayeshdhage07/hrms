import { Location } from '@angular/common';
import { HttpErrorResponse } from '@angular/common/http';
import { ChangeDetectionStrategy, Component, computed, DestroyRef, inject, signal } from '@angular/core';
import { takeUntilDestroyed } from '@angular/core/rxjs-interop';
import { FormBuilder, Validators } from '@angular/forms';
import { ActivatedRoute, Router } from '@angular/router';
import { finalize, Observable } from 'rxjs';
import { AuthService, Challenge, Session } from '../../core/auth/auth.service';

@Component({
  standalone: false,
  changeDetection: ChangeDetectionStrategy.OnPush,
  templateUrl: './auth.component.html',
  styleUrl: './auth.component.scss',
})
export class AuthComponent {
  private readonly auth = inject(AuthService);
  private readonly router = inject(Router);
  private readonly destroy = inject(DestroyRef);
  private readonly route = inject(ActivatedRoute).snapshot;
  private readonly resetToken = new URLSearchParams(this.route.fragment ?? '').get('token') ?? '';
  protected readonly login = this.route.routeConfig?.path === 'login';
  protected readonly forgot = this.route.routeConfig?.path === 'forgot-password';
  protected readonly change = this.route.routeConfig?.path === 'change-password';
  protected readonly title = this.login ? 'Welcome back' : this.forgot ? 'Forgot password?' :
    this.change ? 'Change password' : 'Reset password';
  protected readonly challenge = signal<Challenge | null>(null);
  protected readonly qrImage = signal<string | null>(null);
  protected readonly qrFailed = signal(false);
  protected readonly manual = signal(false);
  private expiresAt = 0;
  private timer?: number;
  private readonly seconds = signal(0);
  protected readonly countdown = computed(() => {
    const left = this.seconds();
    return Math.floor(left / 60) + ':' + String(left % 60).padStart(2, '0');
  });
  protected readonly codes = signal<string[]>([]);
  protected readonly reauth = this.route.queryParamMap.has('reauth');
  protected readonly otp = inject(FormBuilder).nonNullable.control('', [
    Validators.required,
    control => Validators.pattern(this.challenge()?.setupKey ? /^[0-9]{6}$/ : /^(?:[0-9]{6}|[a-fA-F0-9]{32})$/)(control),
  ]);
  protected finish() {
    this.codes.set([]);
    void this.router.navigateByUrl('/dashboard');
  }
  protected restart() {
    window.clearInterval(this.timer);
    this.challenge.set(null);
    this.qrImage.set(null);
    this.qrFailed.set(false);
    this.manual.set(false);
    this.otp.reset();
    this.error.set('');
  }

  private beginChallenge(step: Challenge, email: string) {
    this.challenge.set(step);
    this.visible.set(false);
    if (!step.setupKey) return;

    // Mirror the API's five-minute ticket lifetime. The server enforces expiry.
    this.expiresAt = Date.now() + 300_000;
    this.seconds.set(300);
    this.timer = window.setInterval(() => {
      this.seconds.set(Math.max(0, Math.ceil((this.expiresAt - Date.now()) / 1000)));
      if (this.seconds() === 0) this.expireSetup();
    }, 1000);
    void this.renderQr(step, email);
  }

  private expireSetup() {
    this.restart();
    this.error.set('Setup expired. Sign in again and scan the new QR code.');
  }

  private async renderQr(step: Challenge, email: string) {
    if (!step.setupKey) return;
    try {
      const { default: qr } = await import('qrcode');
      if (this.challenge() !== step || this.destroy.destroyed) return;
      const uri = 'otpauth://totp/HRMS:' + encodeURIComponent(email.trim()) +
        '?secret=' + encodeURIComponent(step.setupKey) + '&issuer=HRMS&algorithm=SHA1&digits=6&period=30';
      const svg = await qr.toString(uri, { type: 'svg', margin: 4, errorCorrectionLevel: 'M' });
      if (this.challenge() === step && !this.destroy.destroyed) {
        this.qrImage.set('data:image/svg+xml;charset=utf-8,' + encodeURIComponent(svg));
      }
    } catch {
      if (this.challenge() === step && !this.destroy.destroyed) this.useManualSetup();
    }
  }

  protected useManualSetup() {
    this.qrFailed.set(true);
    this.qrImage.set(null);
  }
  protected readonly busy = signal(false);
  protected readonly error = signal('');
  protected readonly sent = signal(false);
  protected readonly visible = signal(false);
  protected readonly form = inject(FormBuilder).nonNullable.group({
    email: ['', this.login || this.forgot ? [Validators.required, Validators.email, Validators.maxLength(256)] : []],
    password: ['', this.login || this.change ? [Validators.required, Validators.maxLength(128)] : []],
    next: ['', this.login || this.forgot ? [] :
      [Validators.required, Validators.minLength(15), Validators.maxLength(128), Validators.pattern(/.*\S.*/)]],
  });

  constructor() {
    if (this.route.fragment) inject(Location).replaceState('/auth/' + this.route.routeConfig?.path);
    this.destroy.onDestroy(() => window.clearInterval(this.timer));
  }

  protected submit() {
    if (this.busy()) return;
    this.error.set('');
    this.form.markAllAsTouched();
    const challenge = this.challenge();
    if (challenge?.setupKey && Date.now() >= this.expiresAt) return this.expireSetup();
    if (challenge ? this.otp.invalid : this.form.invalid) return;
    const { email, password, next } = this.form.getRawValue();
    const action: Observable<Session | Challenge | void> = challenge ?
      this.auth.verify(challenge.ticket, this.otp.value) : this.login ? this.auth.login(email, password) :
      this.forgot ? this.auth.forgot(email) : this.change ? this.auth.change(password, next) :
      this.auth.reset(this.resetToken, next);
    this.busy.set(true);
    action.pipe(takeUntilDestroyed(this.destroy), finalize(() => this.busy.set(false))).subscribe({
      next: result => {
        this.form.reset();
        this.restart();
        if (result && 'ticket' in result) {
          this.beginChallenge(result, email);
          return;
        }
        if (result && result.recoveryCodes?.length) this.codes.set(result.recoveryCodes);
        else if (this.login) this.finish();
        else if (this.forgot) this.sent.set(true);
        else this.auth.end();
      },
      error: (e: HttpErrorResponse) => this.error.set(e.status === 429 ? 'Too many attempts. Try again in a minute.' :
        !e.status || e.status >= 500 ? 'Service unavailable. Please try again.' :
        challenge ? 'Use a fresh code or start again if more than five minutes have passed.' :
        e.status === 422 ? 'Choose a less common password.' :
        this.login ? 'Sign-in failed. Check your details or try again later.' :
        this.change ? 'Check your current password and try again.' :
        this.forgot ? 'Check the email address and try again.' : 'This link is invalid or expired. Request a new link.'),
    });
  }
}
