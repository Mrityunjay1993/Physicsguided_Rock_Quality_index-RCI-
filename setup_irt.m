function setup_irt(runTests)
%SETUP_IRT  Add the FLIR Thermal Toolbox to the MATLAB/Octave path.
%   setup_irt          adds this folder to the path for the current session
%   setup_irt(true)    also runs the self-tests (toolbox, AVI reader, irt.ssl)
%   To keep it for future sessions, run  savepath  afterwards (may need
%   administrator rights), or add the addpath line to your startup.m.
here = fileparts(mfilename('fullpath'));
addpath(here);
fprintf('FLIR Thermal Toolbox 1.2.0 added to path: %s\n', here);
fprintf('Type  irtApp  to open the user interface, or  help irt  /  help irt.ssl  for the functions.\n');
if nargin > 0 && runTests
    addpath(fullfile(here, 'tests'));
    run_tests();
    run_avi_tests();
    run_ssl_tests();
end
end
