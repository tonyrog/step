-module(example).
-compile({parse_transform, step_transform}).
-export([test/0, factorial/1, complex_example/2]).

test() ->
    X = 5,
    Y = X + 3,
    io:format("Result: ~p~n", [Y]),
    Y.

factorial(0) -> 
    1;
factorial(N) when N > 0 ->
    N * factorial(N - 1).

complex_example(X, Y) ->
    Z = X + Y,
    Result = case Z of
        N when N > 10 ->
            A = N * 2,
            if 
                A > 50 ->
                    A + 100;
                true ->
                    A + 10
            end;
        N when N > 5 ->
            N + 5;
        N ->
            N
    end,
    Final = Result + Z,
    {ok, Final}.
