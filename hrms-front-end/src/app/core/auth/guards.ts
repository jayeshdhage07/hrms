import { inject } from '@angular/core';
import { CanActivateFn, Router } from '@angular/router';
import { map } from 'rxjs';
import { AuthService } from './auth.service';

export const AuthGuard: CanActivateFn = () => {
  const auth = inject(AuthService);
  const router = inject(Router);
  return auth.restore().pipe(map(ok => ok || router.parseUrl('/auth/login')));
};

export const PermissionGuard: CanActivateFn = route => {
  const auth = inject(AuthService);
  const router = inject(Router);
  const permission: unknown = route.data['permission'];
  return auth.restore().pipe(map(ok => {
    if (!ok) return router.parseUrl('/auth/login');
    return (typeof permission === 'string' && auth.has(permission)) || router.parseUrl('/403');
  }));
};
