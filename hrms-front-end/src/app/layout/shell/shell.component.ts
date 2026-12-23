import { ChangeDetectionStrategy, Component, DestroyRef, inject, signal } from '@angular/core';
import { takeUntilDestroyed } from '@angular/core/rxjs-interop';
import { AuthService } from '../../core/auth/auth.service';
import { environment } from '../../../environments/environment';

@Component({
  selector: 'app-shell',
  standalone: false,
  changeDetection: ChangeDetectionStrategy.OnPush,
  templateUrl: './shell.component.html',
  styleUrl: './shell.component.scss',
})
export class ShellComponent {
  protected readonly auth = inject(AuthService);
  private readonly destroy = inject(DestroyRef);
  protected readonly logoutError = signal(false);
  protected readonly signingOut = signal(false);

  protected logout() {
    this.signingOut.set(true);
    this.logoutError.set(false);
    this.auth.logout().pipe(takeUntilDestroyed(this.destroy)).subscribe({
      next: () => { this.signingOut.set(false); this.expanded.set(false); },
      error: () => { this.signingOut.set(false); this.logoutError.set(true); },
    });
  }
  protected readonly expanded = signal(false);
  protected readonly development = !environment.production;
}
