function TimeEstimationTask()
% TimeEstimationTask
%
% Flow:
% 1. Ask for Participant ID.
% 2. Ask for a folder of images (.jpg/.jpeg/.png, any case).
% 3. Show fullscreen instructions (white on black).
% 4. Randomize the order of the images.
% 5. For EACH IMAGE EXACTLY ONCE:
%       - Show the image fullscreen for a random 5–45 s.
%       - Show a 0–60 second number line.
%         * Mouse starts centered each time (if OS allows).
%         * No marker at first (so previous trial's click doesn't "carry over").
%         * After they MOVE the mouse, a white vertical line follows the cursor.
%         * When they CLICK:
%               - We draw a white X at that clicked location.
%               - We keep that X on screen for 2 seconds.
%               - Then we continue.
%         * No other feedback.
%    After the last image is rated, the task ends. No repeats.
% 6. Show thank-you screen.
% 7. Save CSV with 1 row per image:
%       ParticipantID, DateTimeISO, ImageName, ActualDurationSec, EstimatedDurationSec
%
% CSV save location:
% - The CSV is saved in the parent directory of the image folder you chose.
%
% After it finishes, it prints and also pops up the CSV path.

    rng('shuffle');

    % --- 1) Participant ID ---
    pid = '';
    while isempty(pid)
        a = inputdlg('Enter Participant ID:', 'Participant ID', 1, {''});
        if isempty(a)
            disp('Cancelled.');
            return;
        end
        pid = strtrim(a{1});
    end

    % --- 2) Select image folder ---
    imgDir = uigetdir(pwd, 'Select folder containing images (jpg/jpeg/png)');
    if isequal(imgDir, 0)
        disp('Cancelled.');
        return;
    end

    files = listImageFiles(imgDir);
    if isempty(files)
        errordlg('No .jpg/.jpeg/.png images found in the selected folder.', 'No Images');
        return;
    end

    % Randomize order so images are shown in random sequence, once each
    nTrials = numel(files);
    order = randperm(nTrials);
    files = files(order);

    % Random presentation durations between 5 and 45 seconds
    plannedDur = 1 + (60-5).*rand(1, nTrials);

    % --- CSV save path setup ---
    % Parent directory of the image folder
    parentDir = fileparts(imgDir);
    dtstr     = datestr(now, 'yyyy-mm-dd_HHMMSS');
    outFile   = fullfile(parentDir, sprintf('TimeEst_%s_%s.csv', sanitize(pid), dtstr));

    % --- Try Psychtoolbox first ---
    usePTB = (exist('Screen', 'file') == 3) || (exist('Screen', 'file') == 2);

    try
        if usePTB
            runPTB(pid, files, plannedDur, outFile);
        else
            runMATLABFigure(pid, files, plannedDur, outFile);
        end
    catch ME
        warning('Psychtoolbox/fullscreen path failed (%s). Falling back to MATLAB figure.', ME.message);
        runMATLABFigure(pid, files, plannedDur, outFile);
    end

    % Tell you where the file went
    fprintf('\nData saved to:\n%s\n\n', outFile);
    try
        msgbox(sprintf('Data saved to:\n%s', outFile), 'Saved');
    catch
    end
end

%% =================== Psychtoolbox path ===================
function runPTB(pid, files, plannedDur, outFile)
    AssertOpenGL;
    Screen('Preference','SkipSyncTests', 1); % relax sync for laptops / dev

    screens = Screen('Screens');
    screenNumber = max(screens);
    white = WhiteIndex(screenNumber);
    black = BlackIndex(screenNumber);

    % True fullscreen, black background
    [win, winRect] = Screen('OpenWindow', screenNumber, black);
    HideCursor(win);
    ListenChar(2);

    try
        % -------- Instructions (slightly smaller text) --------
        Screen('TextSize', win, bestTextSizeAdj(winRect, 0.06, 36, 96, -2));
        instr = ['Welcome!\n\n' ...
                 'You will see a series of images. Each image will stay on the screen briefly.\n' ...
                 'After each image, you will see a time line from 0 to 60 seconds.\n' ...
                 'Move the mouse, then CLICK where you think the display time falls.\n' ...
                 'An X will briefly mark your answer.\n' ...
                 'No further feedback will be given.\n\n' ...
                 'Press any key to begin.'];
        DrawFormattedText(win, instr, 'center', 'center', white, 70);
        Screen('Flip', win);
        KbStrokeWait;

        nTrials = numel(files);
        results = cell(nTrials, 5);

        % Loop over EACH image exactly once
        for t = 1:nTrials
            % ---- Load and show image ----
            img = imread(fullfile(files(t).folder, files(t).name));
            if size(img,3) == 1
                img = repmat(img, [1 1 3]); % ensure RGB
            end
            tex = Screen('MakeTexture', win, img);

            [sW, sH] = deal(winRect(3), winRect(4));
            [ih, iw, ~] = size(img);
            imgAspect = iw / ih;
            scrAspect = sW / sH;
            if imgAspect > scrAspect
                drawW = sW; drawH = sW / imgAspect;
            else
                drawH = sH; drawW = sH * imgAspect;
            end
            dstRect = CenterRectOnPoint([0 0 drawW drawH], sW/2, sH/2);

            Screen('FillRect', win, black);
            Screen('Flip', win);

            Screen('DrawTexture', win, tex, [], dstRect);
            tOn = Screen('Flip', win);

            WaitSecs(plannedDur(t));

            Screen('FillRect', win, black);
            tOff = Screen('Flip', win);
            actualDur = tOff - tOn;

            % ---- Number line 0–60 ----
            estSec = ptbNumberLine(win, white, 0, 60, winRect);

            % ---- Save trial row ----
            results(t,:) = {pid, datestr(now,'yyyy-mm-ddTHH:MM:SS'), ...
                            files(t).name, actualDur, estSec};

            Screen('Close', tex); % cleanup texture
            HideCursor(win);      % hide cursor again for the next image
        end

        % -------- Thank you (slightly smaller text) --------
        Screen('TextSize', win, bestTextSizeAdj(winRect, 0.06, 36, 96, -2));
        thanks = 'Thank you for your participation.';
        DrawFormattedText(win, thanks, 'center', 'center', white, 70);
        Screen('Flip', win);
        KbStrokeWait;

        % -------- Save CSV --------
        T = cell2table(results, 'VariableNames', ...
            {'ParticipantID','DateTimeISO','ImageName','ActualDurationSec','EstimatedDurationSec'});
        writetable(T, outFile);

    catch ME
        sca; ShowCursor; ListenChar(0);
        rethrow(ME);
    end

    sca;
    ShowCursor;
    ListenChar(0);
end

function estSec = ptbNumberLine(win, color, minVal, maxVal, winRect)
    % Interactive number line for Psychtoolbox.
    % - Cursor recenters
    % - No marker until movement (prevents previous trial carryover)
    % - Marker follows cursor after movement
    % - On click: draw smaller X at chosen time for 2 seconds
    % - Then clear screen so it doesn't linger

    [sW, sH] = deal(winRect(3), winRect(4));
    left  = round(0.1 * sW);
    right = round(0.9 * sW);
    yLine = round(0.6 * sH);

    % Center the cursor near ~30 s
    centerX = round((left + right)/2);
    try
        SetMouse(centerX, yLine, win);
    catch
    end

    ShowCursor('Arrow', win);

    baseTextSize = bestTextSizeAdj(winRect, 0.05, 28, 72, -2);

    % Track movement so we don't show marker until they actually move
    [mxPrev, ~, ~] = GetMouse(win);
    hasMoved = false;

    finalClickX   = NaN;
    mouseButtons  = 0;

    % ---- interactive loop until click ----
    while true
        [mx, ~, mouseButtons] = GetMouse(win);

        % detect movement
        if abs(mx - mxPrev) > 1
            hasMoved = true;
        end
        mxPrev = mx;

        % clamp x to number-line range
        mxClamped = min(max(mx, left), right);

        % draw frame
        Screen('FillRect', win, BlackIndex(win));

        % instruction text
        Screen('TextSize', win, baseTextSize);
        instr = 'Move the mouse, then CLICK on the line to indicate how long the image was shown (in seconds).';
        DrawFormattedText(win, instr, 'center', round(0.25 * sH), color, 80);

        % main line
        Screen('DrawLine', win, color, left, yLine, right, yLine, 6);

        % ticks + labels
        vals = minVal:5:maxVal;
        for v = vals
            xTick = left + (v - minVal)/(maxVal - minVal) * (right - left);
            Screen('DrawLine', win, color, xTick, yLine-25, xTick, yLine+25, 4);
            DrawFormattedText(win, sprintf('%d', v), xTick-15, yLine+40, color);
        end

        % live vertical marker ONLY after they move this trial
        if hasMoved
            Screen('DrawLine', win, color, mxClamped, yLine-40, mxClamped, yLine+40, 2);
        end

        Screen('Flip', win);

        if any(mouseButtons)
            finalClickX = mxClamped;
            break;
        end

        WaitSecs(0.01);
    end

    % Convert click X to seconds
    finalClickX = min(max(finalClickX, left), right);
    estSec = minVal + (finalClickX - left)/(right - left) * (maxVal - minVal);

    % -----------------------
    % SHOW THE "X" FOR 2 sec
    % -----------------------

    % Redraw timeline
    Screen('FillRect', win, BlackIndex(win));

    % timeline line
    Screen('DrawLine', win, color, left, yLine, right, yLine, 6);

    % ticks + labels again
    vals = minVal:5:maxVal;
    for v = vals
        xTick = left + (v - minVal)/(maxVal - minVal) * (right - left);
        Screen('DrawLine', win, color, xTick, yLine-25, xTick, yLine+25, 4);
        DrawFormattedText(win, sprintf('%d', v), xTick-15, yLine+40, color);
    end

    % smaller X (half size)
    xHalfW = 7;   % horizontal half-size in pixels
    xHalfH = 20;  % vertical half-size in pixels
    Screen('DrawLine', win, color, ...
        finalClickX - xHalfW, yLine - xHalfH, ...
        finalClickX + xHalfW, yLine + xHalfH, 4);
    Screen('DrawLine', win, color, ...
        finalClickX - xHalfW, yLine + xHalfH, ...
        finalClickX + xHalfW, yLine - xHalfH, 4);

    Screen('Flip', win);
    WaitSecs(2);  % show X + line for exactly 2 seconds

    % -----------------------
    % CLEAR SCREEN RIGHT AWAY
    % -----------------------
    Screen('FillRect', win, BlackIndex(win));
    Screen('Flip', win);

    % Debounce mouse so holding the click doesn't count for next trial
    while any(mouseButtons)
        [~, ~, mouseButtons] = GetMouse(win);
        WaitSecs(0.01);
    end
end

function sz = bestTextSize(winRect, fracOfHeight, minSz, maxSz)
    h = winRect(4) - winRect(2);
    sz = max(minSz, min(maxSz, round(h * fracOfHeight)));
end

function sz = bestTextSizeAdj(winRect, fracOfHeight, minSz, maxSz, deltaPt)
    % bestTextSize, but nudged by deltaPt (e.g., -2 pts)
    base = bestTextSize(winRect, fracOfHeight, minSz, maxSz);
    sz   = max(minSz, min(maxSz, base + deltaPt));
end

%% =================== MATLAB Figure fallback ===================
function runMATLABFigure(pid, files, plannedDur, outFile)
    % Fullscreen black figure using base MATLAB (no PTB).
    f = figure('Color', 'k', 'MenuBar', 'none', 'ToolBar', 'none', ...
               'WindowState', 'fullscreen', 'NumberTitle', 'off', 'Name', '');
    ax = axes('Parent', f, 'Position', [0 0 1 1]);
    axis(ax, 'off');
    set(ax, 'XLim', [0 1], 'YLim', [0 1], 'Color', 'k');

    % -------- Instructions (slightly smaller font sizes) --------
    instrLines = { ...
        'Welcome!' '' ...
        'You will see a series of images. Each image will stay on the screen briefly.' ...
        'After each image, you will see a time line from 0 to 60 seconds.' ...
        'Move the mouse, then CLICK where you think the display time falls.' ...
        'An X will briefly mark your answer.' ...
        'No other feedback will be given.' '' ...
        'Press any key to begin.'};

    cla(ax); hold(ax,'off');
    text(ax, 0.5, 0.5, strjoin(instrLines, '\n'), ...
         'Color','w', ...
         'HorizontalAlignment','center', ...
         'FontSize',42, ...   % was 0.05
         'Interpreter','none');
    drawnow;
    waitforbuttonpress;

    nTrials = numel(files);
    results = cell(nTrials, 5);

    % Loop over EACH image exactly once
    for t = 1:nTrials
        % Reset axis for clean image draw (prevents gray-box bug)
        cla(ax);
        hold(ax,'off');
        axis(ax,'off');
        set(ax, 'Position', [0 0 1 1], 'Color','k');

        % ---- Present image ----
        img = imread(fullfile(files(t).folder, files(t).name));
        imshow(img, 'Parent', ax, 'Border', 'tight');
        axis(ax,'off');
        drawnow;

        tOn = tic;
        pause(plannedDur(t));
        actualDur = toc(tOn);

        % ---- Number line 0–60 ----
        estSec = matlabNumberLine(f, ax, 0, 60);

        % ---- Save trial row ----
        results(t,:) = {pid, datestr(now,'yyyy-mm-ddTHH:MM:SS'), ...
                        files(t).name, actualDur, estSec};
    end

    % -------- Thank you (slightly smaller font) --------
    cla(ax); hold(ax,'off');
    text(ax, 0.5, 0.5, 'Thank you for your participation.', ...
         'Color','w', ...
         'HorizontalAlignment','center', ...
         'FontUnits','normalized','FontSize',0.055);  % was 0.06
    drawnow;
    pause(1.0);

    % -------- Save CSV --------
    T = cell2table(results, 'VariableNames', ...
        {'ParticipantID','DateTimeISO','ImageName','ActualDurationSec','EstimatedDurationSec'});
    writetable(T, outFile);

    if isvalid(f)
        close(f);
    end
end

function estSec = matlabNumberLine(figHandle, ax, minVal, maxVal)
    % MATLAB fallback number line.
    % - Mouse warps to ~30s (if allowed).
    % - No marker until movement this trial.
    % - Marker follows mouse after movement.
    % - On click: draw smaller X at chosen spot, hold 2s.
    % - Then immediately clear the axis to black.

    cla(ax);
    hold(ax,'on');
    set(ax, 'Color','k','XLim',[0 1],'YLim',[0 1]);
    axis(ax,'off');

    xLeft  = 0.1;
    xRight = 0.9;
    yLine  = 0.6;

    % Instruction (slightly smaller font)
    text(ax, 0.5, 0.25, ...
        'Move the mouse, then CLICK on the line to indicate how long the image was shown (seconds).', ...
        'Color','w','HorizontalAlignment','center', ...
        'FontUnits','normalized','FontSize',0.036, ...
        'Interpreter','none');

    % Main line
    line(ax, [xLeft xRight],[yLine yLine], 'Color','w','LineWidth',6);

    % Tick marks & labels
    vals = minVal:5:maxVal;
    for i = 1:numel(vals)
        v  = vals(i);
        xv = xLeft + (v - minVal)/(maxVal - minVal)*(xRight - xLeft);
        line(ax,[xv xv],[yLine-0.02 yLine+0.02], 'Color','w','LineWidth',3);
        text(ax, xv, yLine+0.05, num2str(v), ...
            'Color','w','HorizontalAlignment','center', ...
            'FontUnits','normalized','FontSize',0.036);
    end

    % Live marker (hidden until movement)
    markerLine = line(ax,[NaN NaN],[yLine-0.04 yLine+0.04], ...
        'Color','w','LineWidth',2);

    drawnow;

    % Warp mouse to ~middle of line so last trial isn't visually reused
    try
        axPosPix  = getpixelposition(ax, true); % [left,bottom,width,height] px
        centerNorm = (xLeft + xRight)/2;
        centerPixX = axPosPix(1) + centerNorm*axPosPix(3);
        centerPixY = axPosPix(2) + yLine     *axPosPix(4);
        set(0,'PointerLocation',[centerPixX, centerPixY]);
    catch
    end

    clicked   = false;
    clickX    = NaN;
    hasMoved  = false;

    cp0   = get(ax,'CurrentPoint');
    prevX = cp0(1,1);

    % capture click
    set(figHandle, 'WindowButtonDownFcn', @clickCallback);

    % ---- interactive loop until click ----
    while ~clicked && ishandle(figHandle) && ishandle(ax)
        cp = get(ax, 'CurrentPoint');
        mxNorm = cp(1,1);  % cursor x in [0,1] axes units

        if abs(mxNorm - prevX) > 0.002
            hasMoved = true;
        end
        prevX = mxNorm;

        % clamp marker to [xLeft, xRight]
        mxClamped = min(max(mxNorm, xLeft), xRight);

        if hasMoved
            set(markerLine, 'XData',[mxClamped mxClamped], ...
                            'YData',[yLine-0.04 yLine+0.04]);
        else
            set(markerLine, 'XData',[NaN NaN], 'YData',[NaN NaN]);
        end

        drawnow;
        pause(0.01);
    end

    % stop click capture
    set(figHandle, 'WindowButtonDownFcn', '');

    % Map click to seconds
    if isnan(clickX)
        estSec = 30;
        clickXClamped = xLeft + 0.5*(xRight-xLeft);
    else
        clickXClamped = min(max(clickX, xLeft), xRight);
        estSec = minVal + (clickXClamped - xLeft)/(xRight - xLeft)*(maxVal - minVal);
    end

    % -----------------------
    % SHOW THE "X" FOR 2 sec
    % -----------------------

    % Hide live marker first
    set(markerLine, 'XData',[NaN NaN], 'YData',[NaN NaN]);

    % draw a smaller X at the chosen spot
    xHalfW = 0.015;  % horizontal half-size in normalized units
    xHalfH = 0.015;    % vertical   half-size in normalized units
    line(ax, [clickXClamped - xHalfW, clickXClamped + xHalfW], ...
            [yLine        - xHalfH, yLine        + xHalfH], ...
        'Color','r','LineWidth',3);
    line(ax, [clickXClamped - xHalfW, clickXClamped + xHalfW], ...
            [yLine        + xHalfH, yLine        - xHalfH], ...
        'Color','r','LineWidth',3);

    drawnow;
    pause(2);  % show X + line for exactly 2 seconds

    % -----------------------
    % CLEAR SCREEN RIGHT AWAY
    % -----------------------
    cla(ax);             % clear axes content
    set(ax,'Color','k'); % keep black background
    axis(ax,'off');
    drawnow;

    hold(ax,'off');

    function clickCallback(~, ~)
        cp_local = get(ax, 'CurrentPoint');
        mxNorm_local = cp_local(1,1);
        clickX = mxNorm_local;
        clicked = true;
    end
end

%% =================== Utility helpers ===================
function fileList = listImageFiles(imgDir)
    % Collect .jpg/.jpeg/.png in any case and REMOVE DUPLICATES.
    % On Windows/macOS, '*.jpg' can also match 'IMG001.JPG', so '*.JPG'
    % would return the same file again. We dedupe by absolute path.

    exts = {'*.jpg','*.jpeg','*.png','*.JPG','*.JPEG','*.PNG'};
    rawList = [];

    for i = 1:numel(exts)
        rawList = [rawList; dir(fullfile(imgDir, exts{i}))]; %#ok<AGROW>
    end

    % Build absolute paths for each found file
    fullPaths = cell(numel(rawList),1);
    for k = 1:numel(rawList)
        fullPaths{k} = fullfile(rawList(k).folder, rawList(k).name);
    end

    % Deduplicate by absolute path
    [~, uniqIdx] = unique(fullPaths, 'stable');
    fileList = rawList(uniqIdx);
end

function s = sanitize(x)
    s = regexprep(x, '[^\w\-]+', '_');
end

