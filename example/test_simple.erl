-module(test_simple).
-compile({parse_transform, step_transform}).
-export([f/1, g/1, h/1]).

f(X) ->
    case X of
        1 -> a
    end.

g(X) ->
    100+X.

h(X) ->
    g(X+X).
