'use strict';
import { scan_all } from './panel_scan.uc';
let wanted = length(ARGV) ? hexdec(ARGV[0]) : null;
print(sprintf('%J',scan_all(wanted)));
