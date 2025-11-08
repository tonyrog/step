-module(step_epxw).

-export([start/0]).
-export([stop/1]).
-export([set_file/3]).
-export([set_line/5]).
-export([input/1]).
-export([output/2]).
-export([error/2]).


-define(LEFT_MARGIN, 0).
-define(TOP_MARGIN, 0).
-define(FONT_SIZE, 20).
-define(FONT_HI_COLOR, {255,255,255,0}).
-define(FONT_BG_COLOR, {255,255,255,255}).
-define(FONT_FG_COLOR, {0,25,25,25}).
%% start text window

-define(RIGHT_RATIO,    0.20).  %% 20% frame view
-define(BOTTOM_RATIO,   0.20).  %% 20% micro shell
-define(CODE_WIDTH(W),  trunc(W*(1+RIGHT_RATIO))).
-define(CODE_HEIGHT(H), trunc(H*(1+BOTTOM_RATIO))).

-define(WINDOW_WIDTH, 1400).
-define(WINDOW_HEIGHT, 1050).
-define(CONTENT_WIDTH(W), trunc(W*(1-?RIGHT_RATIO))).
-define(CONTENT_HEIGHT(H), trunc(H*(1-?BOTTOM_RATIO))).
-define(RIGHT_WIDTH(W),   trunc(W*?RIGHT_RATIO)).
-define(BOTTOM_HEIGHT(H),   trunc(H*?BOTTOM_RATIO)).

start() ->
    epx:start(),
    {ok,Win} = 
	epxw:start(#{ 
		     init => fun win_init/1,
		     draw => fun win_draw/3,
		     configure => fun win_configure/2,
		     handle_call => fun win_call/3 },
		   [0, {}],
		   [{width, ?CONTENT_WIDTH(?WINDOW_WIDTH)},
		    {height, ?CONTENT_HEIGHT(?WINDOW_HEIGHT)},
		    {window_font_size, ?FONT_SIZE},
		    {right_bar, ?RIGHT_WIDTH(?WINDOW_WIDTH)},
		    {bottom_bar, ?BOTTOM_HEIGHT(?WINDOW_HEIGHT)},
		    {title, "Debug"}]),
    Win.

stop(Win) ->
    gen_server:call(Win, {stop,[]}).

set_file(Win, Proc, FileData) ->
    gen_server:call(Win, {set_file, [Proc, FileData]}).

set_line(Win, Proc, Tag, Info, Line) ->
    gen_server:call(Win, {set_line, [Proc, Tag, Info, Line]}).

input(Win) ->
    gen_server:call(Win, {input, []}).

output(Win, Data) ->
    gen_server:call(Win, {output, [Data]}).

error(Win, Data) ->
    gen_server:call(Win, {error, [Data]}).


win_init([Line, Lines]) ->
    {ok, #{ line => Line, 
	    lines => Lines }}.

win_draw(Pixmap, Region, User) ->
    case User of
	#{ lines := {} } -> %% no data to display
	    User;
	#{ lines := Lines, line := Line, 
	   top_line := TopLine, window_lines := N,
	   view_pos := VP } ->
	    GH = epxw:window_info_get(glyph_height),
	    GA = epxw:window_info_get(glyph_ascent),
	    epx_gc:set_fill_style(solid),
	    epx_gc:set_foreground_color(?FONT_FG_COLOR),
	    {_,_,Dx,_} = Region,
	    case epxw:view_pos() of
		VP ->
		    Y0 = (TopLine-1)*GH + GA, %% top line position
		    draw_lines(N, Pixmap, 0, Y0, Dx, +GH, GA, Line, 
			       TopLine, Lines),
		    User;
		{_Tx,Ty} ->
		    WinTopLine = trunc(Ty / GH) + 1,
		    Y0 = (WinTopLine-1)*GH + GA, %% top line position
		    draw_lines(N, Pixmap, 0, Y0, Dx, +GH, GA, Line,
			       WinTopLine, Lines),
		    User
	    end
    end.

%%
%% Recalculate the window top_line etx for the new 
%% window dimensions
%%
win_configure({_X,_Y,W,H}, User) ->
    Line = maps:get(line, User, 1),
    GH = epxw:window_info_get(glyph_height),
    BottomHeight = ?BOTTOM_HEIGHT(H),
    RightWidth   = ?RIGHT_WIDTH(W),
    ContentHeight = ?CONTENT_HEIGHT(H),
    WinLines = ContentHeight div GH,
    BottomLines = BottomHeight div GH,
    User1 = User#{ window_lines => WinLines,
		   bottom_lines => BottomLines },
    TopLine = top_line(Line, User1),
    epxw:window_info_set(right_bar, RightWidth),
    epxw:window_info_set(bottom_bar, BottomHeight),
    epxw:invalidate(),
    User1#{ top_line => TopLine }.

win_call({set_file, [_Proc, FileData]}, _From, User) ->
    Lines = maps:get(lines, FileData),
    FileName = maps:get(filename, FileData),
    epx:window_adjust(epxw:window(), [{name, FileName}]),
    N = maps:get(num_lines, FileData),
    M = maps:get(line_length, FileData),
    GW = epxw:window_info_get(glyph_width),
    GH = epxw:window_info_get(glyph_height),
    Height = N*GH,
    Width  = M*GW,
    H  = epxw:height(),
    BottomHeight = ?BOTTOM_HEIGHT(H),
    ContentHeight = ?CONTENT_HEIGHT(H),

    WinLines = ContentHeight div GH,
    BottomLines = BottomHeight div GH,
    epxw:set_view_size(Width, Height),
    epxw:invalidate(),
    {reply, ok, User#{ lines => Lines,
		       line => 1, 
		       top_line => 1,
		       view_width => Width,
		       view_height => Height, %% vew size
		       window_lines => WinLines,  %% max lines in window
		       bottom_lines => BottomLines,
		       view_pos => epxw:view_pos()
		     }};
win_call({set_line, [_Proc, Tag, _Info, Line]}, _From, User) ->
    erlang:display({tag, Tag, line, Line}),
    User1 = set_line(Line, User),
    {reply, ok, User1};
win_call({input, []}, _From, User) ->
    Line = io:get_line('>>'),
    {reply, Line, User};
win_call({output, [Chars]}, _From, User) ->
    io:put_chars(Chars),
    {reply, ok, User};
win_call({error, [Chars]}, _From, User) ->
    io:put_chars(["ERROR ",Chars, "\r\n"]),
    {reply, ok, User};
win_call({stop, []}, _From, User) ->
    {stop, normal, User};
win_call(_Call, _From, User) ->
    {reply, {error, bad_call}, User}.

set_line(Line, User) ->
    TopLine = top_line(Line, User),
    GH = epxw:window_info_get(glyph_height),
    Y = (TopLine-1)*GH,
    epxw:set_view_ypos(Y),
    epxw:invalidate(),
    User#{ line => Line, top_line => TopLine,
	   view_pos => epxw:view_pos() }.
	       
top_line(Line, User) ->
    NumLines = maps:get(window_lines, User, 0),
    MidLine  = NumLines div 2,
    max(1, Line - MidLine).


draw_lines(I, Pixmap, X, Y, Dx, Dy, Ga, CurLine, L, Lines) 
  when I > 0, L =< tuple_size(Lines) ->
    String = element(L, Lines),
    if CurLine =:= L ->
	    epx_gc:set_fill_color(?FONT_HI_COLOR);
       true ->
	    epx_gc:set_fill_color(?FONT_BG_COLOR)
    end,
    epx:draw_rectangle(Pixmap, X+?LEFT_MARGIN, Y+?TOP_MARGIN-Ga, Dx, Dy),
    epx:draw_string(Pixmap, X+?LEFT_MARGIN, Y+?TOP_MARGIN, String),
    draw_lines(I-1, Pixmap, X, Y+Dy, Dx, Dy, Ga, CurLine, L+1, Lines);
draw_lines(_I, _Pixmap, _X, _Y, _Wr, _Dy, _Ga, _CurLine, _L, _Lines) ->
    ok.
