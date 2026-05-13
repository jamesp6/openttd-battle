/*
 * main.nut — Stage 1 MainGS.
 *
 * Behaviour:
 *   - On every game tick of the main loop:
 *       * Drain script events. On ET_COMPANY_NEW, grant the starter
 *         cash bonus to the new company (must wait for the human
 *         to start as a company; Start() fires before that happens).
 *       * Re-scan industries and draw the Chebyshev-distance-R
 *         perimeter around any newly-discovered Outpost (so funding
 *         an Outpost mid-game produces signs immediately).
 *   - Save/Load preserves the set of Outposts whose perimeters were
 *     already drawn, so reload doesn't duplicate signs.
 *
 * No consumption / demolition yet — those land in Phase 3 of
 * design/stage1_tasks.md.
 */

require("config.nut");

// Chebyshev distance: max(|dx|, |dy|). Squirrel has no built-in max.
function _abs(v) { return v < 0 ? -v : v; }
function _max(a, b) { return a > b ? a : b; }

class MainGS extends GSController {
    outpost_type   = -1;
    bonus_pending  = true;
    drawn_outposts = null;   // table: industry_id -> true
}

function MainGS::Start() {
    GSLog.Info("Outpost GS: Start()");

    // Squirrel quirk: class-level field defaults are shared references
    // unless re-initialised per instance.
    if (this.drawn_outposts == null) this.drawn_outposts = {};
    this.bonus_pending = (Config.starter_cash_bonus > 0);

    while (true) {
        DrainEvents();

        if (this.outpost_type == -1) {
            this.outpost_type = FindOutpostType();
            if (this.outpost_type != -1) {
                GSLog.Info("Outpost industry type id = " + this.outpost_type);
            }
        }

        if (this.outpost_type != -1) {
            DrawNewPerimeters();
        }

        GSController.Sleep(74);   // ~1 game day
    }
}

function MainGS::DrainEvents() {
    while (GSEventController.IsEventWaiting()) {
        local e = GSEventController.GetNextEvent();
        local et = e.GetEventType();

        if (et == GSEvent.ET_COMPANY_NEW && this.bonus_pending) {
            local ce  = GSEventCompanyNew.Convert(e);
            local cid = ce.GetCompanyID();
            local ok = GSCompany.ChangeBankBalance(
                cid,
                Config.starter_cash_bonus,
                GSCompany.EXPENSES_OTHER,
                GSMap.TILE_INVALID
            );
            GSLog.Info(
                "Granted starter cash bonus " + Config.starter_cash_bonus +
                " to company " + cid + " (ok=" + ok + ")"
            );
            this.bonus_pending = false;
        }
    }
}

function MainGS::FindOutpostType() {
    local types = GSIndustryTypeList();
    foreach (type_id, _ in types) {
        local name = GSIndustryType.GetName(type_id);
        if (Config.verbose_logging) {
            GSLog.Info("Industry type " + type_id + ": " + name);
        }
        if (name == "Outpost") return type_id;
    }
    return -1;
}

function MainGS::DrawNewPerimeters() {
    local all = GSIndustryList();
    foreach (industry_id, _ in all) {
        if (GSIndustry.GetIndustryType(industry_id) != this.outpost_type) continue;
        if (industry_id in this.drawn_outposts) continue;
        DrawPerimeter(industry_id);
        this.drawn_outposts[industry_id] <- true;
    }
}

function MainGS::DrawPerimeter(industry_id) {
    local centre = GSIndustry.GetLocation(industry_id);
    local cx = GSMap.GetTileX(centre);
    local cy = GSMap.GetTileY(centre);
    local map_x = GSMap.GetMapSizeX();
    local map_y = GSMap.GetMapSizeY();
    local r = Config.territory_radius;
    local sign_text = Config.sign_character;
    local placed = 0;

    for (local dx = -r; dx <= r; dx++) {
        for (local dy = -r; dy <= r; dy++) {
            if (_max(_abs(dx), _abs(dy)) != r) continue;
            local x = cx + dx;
            local y = cy + dy;
            if (x < 1 || y < 1 || x >= map_x - 1 || y >= map_y - 1) continue;
            local t = GSMap.GetTileIndex(x, y);
            if (!GSMap.IsValidTile(t)) continue;
            GSSign.BuildSign(t, sign_text);
            placed++;
        }
    }
    GSLog.Info("Outpost " + industry_id + ": placed " + placed + " perimeter signs");
}

function MainGS::Save() {
    // Persist which Outposts already have perimeter signs drawn, so
    // we don't duplicate them on reload. Keys must be strings in saved
    // tables; encode the integer industry id as a string.
    local saved = {};
    if (this.drawn_outposts != null) {
        foreach (id, _ in this.drawn_outposts) {
            saved[id.tostring()] <- true;
        }
    }
    return { drawn = saved, bonus_pending = this.bonus_pending };
}

function MainGS::Load(version, data) {
    this.drawn_outposts = {};
    this.bonus_pending  = true;

    if (typeof data == "table") {
        if ("drawn" in data && typeof data.drawn == "table") {
            foreach (k, _ in data.drawn) {
                this.drawn_outposts[k.tointeger()] <- true;
            }
        }
        if ("bonus_pending" in data) {
            this.bonus_pending = data.bonus_pending;
        }
    }
    GSLog.Info(
        "Load v" + version +
        ": restored " + this.drawn_outposts.len() + " known Outposts, " +
        "bonus_pending=" + this.bonus_pending
    );
}
