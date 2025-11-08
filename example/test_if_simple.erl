-module(test_if_simple).

-compile({parse_transform, step_transform}).
-export([f/1]).

f(X) ->
    Z = if X > 1 -> Y = 1, X + Y;
	   X < 1 -> Y = 3, X
	end,
    A = Y + 1,
    B = Z,
    {A,B}.
