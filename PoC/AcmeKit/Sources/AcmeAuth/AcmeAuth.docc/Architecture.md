# Architecture

How the authentication types fit together.

@Metadata {
    @PageKind(article)
}

## Overview

![The session lifecycle](session-lifecycle)

@Row {
    @Column {
        ``SessionManager`` talks to an ``AuthenticationService``.
    }
    @Column {
        ``SessionStore`` is the only type views observe.
    }
}

See ``SessionManager/restoreSession()`` for the entry point.
