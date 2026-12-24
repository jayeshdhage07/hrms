import { HttpErrorResponse, HttpInterceptorFn } from '@angular/common/http';
import { inject } from '@angular/core';
import { Router } from '@angular/router';
import { catchError, of, switchMap, throwError } from 'rxjs';
import { environment } from '../../../environments/environment';
import { AuthService } from './auth.service';

export const authInterceptor: HttpInterceptorFn = (request, next) => {
  const base = environment.apiBaseUrl + '/';
  if (!request.url.startsWith(base)) return next(request);
  const path = request.url.slice(base.length).split('?')[0];
  if (['auth/login', 'auth/verify', 'auth/refresh', 'auth/logout', 'auth/forgot-password', 'auth/reset-password', 'health']
      .includes(path)) return next(request);

  const auth = inject(AuthService);
  const router = inject(Router);
  const token = auth.token();
  const user = auth.profile()?.userId;
  const send = (jwt: string) => next(request.clone({ setHeaders: { Authorization: 'Bearer ' + jwt } }));
  if (!token) return next(request);
  return send(token).pipe(
    catchError((error: HttpErrorResponse) => {
      if (error.status !== 401 || auth.profile()?.userId !== user) return throwError(() => error);
      // A late 401 can arrive after another request has already refreshed the token.
      const fresh = token !== auth.token() ? of({ accessToken: auth.token()! }) : auth.refresh();
      return fresh.pipe(
        catchError((failure: unknown) => {
          if (!auth.token()) auth.end();
          return throwError(() => failure);
        }),
        switchMap(session => send(session.accessToken)),
      );
    }),
    catchError((error: HttpErrorResponse) => {
      if (error.status === 403 && error.headers?.has('X-Hrms-Reauthenticate')) {
        auth.end();
        void router.navigateByUrl('/auth/login?reauth=1');
      } else if (error.status === 403) void router.navigateByUrl('/403');
      return throwError(() => error);
    }),
  );
};
