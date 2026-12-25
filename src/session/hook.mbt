// Copyright 2026 Leo Cheng
// SPDX-License-Identifier: Apache-2.0

///|
/// Reusable unit-of-work and query interceptor bridging into [`Session`] and
/// [`AsyncSession`] execution boundaries.
pub(open) trait Interceptor {
  fn before_flush(Self, HookContext) -> Unit raise @moondb.DbError
  fn after_flush(Self, HookContext) -> Unit raise @moondb.DbError
  fn before_execute(Self, String, Array[@moondb.Value]) -> Unit raise @moondb.DbError
}

///|
/// Attach an [`Interceptor`] to this synchronous session.
pub fn Session::add_interceptor(
  self : Session,
  interceptor : &Interceptor,
) -> Unit {
  self.core.interceptors.push(interceptor)
  self.on(BeforeFlush, ctx => interceptor.before_flush(ctx))
  self.on(AfterFlush, ctx => interceptor.after_flush(ctx))
}

///|
/// Attach an [`Interceptor`] to this asynchronous session.
pub fn AsyncSession::add_interceptor(
  self : AsyncSession,
  interceptor : &Interceptor,
) -> Unit {
  self.core.interceptors.push(interceptor)
  self.on(BeforeFlush, ctx => interceptor.before_flush(ctx))
  self.on(AfterFlush, ctx => interceptor.after_flush(ctx))
}
