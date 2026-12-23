import { Location } from '@angular/common';
import { HttpErrorResponse } from '@angular/common/http';
import { ChangeDetectionStrategy, Component, DestroyRef, inject, signal } from '@angular/core';
import { takeUntilDestroyed } from '@angular/core/rxjs-interop';
import { FormBuilder, Validators } from '@angular/forms';
import { ActivatedRoute, Router } from '@angular/router';
import { finalize, Observable } from 'rxjs';
import { AuthService } from '../../core/auth/auth.service';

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
  }

  protected submit() {
    if (this.busy()) return;
    this.error.set('');
    this.form.markAllAsTouched();
    if (this.form.invalid) return;
    const { email, password, next } = this.form.getRawValue();
    const action: Observable<unknown> = this.login ? this.auth.login(email, password) :
      this.forgot ? this.auth.forgot(email) : this.change ? this.auth.change(password, next) :
      this.auth.reset(this.resetToken, next);
    this.busy.set(true);
    action.pipe(takeUntilDestroyed(this.destroy), finalize(() => this.busy.set(false))).subscribe({
      next: () => {
        this.form.reset();
        if (this.login) void this.router.navigateByUrl('/dashboard');
        else if (this.forgot) this.sent.set(true);
        else this.auth.end();
      },
      error: (e: HttpErrorResponse) => this.error.set(e.status === 429 ? 'Too many attempts. Try again in a minute.' :
        !e.status || e.status >= 500 ? 'Service unavailable. Please try again.' :
        this.login ? 'Sign-in failed. Check your details or try again later.' :
        this.change ? 'Check your current password and try again.' :
        this.forgot ? 'Check the email address and try again.' : 'This link is invalid or expired. Request a new link.'),
    });
  }
}
