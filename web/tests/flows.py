"""Black-box smoke tests against a local or published static site.

These use new, isolated browser contexts. No account or real health data.
"""
import argparse
import time
from playwright.sync_api import sync_playwright, expect


def run(browser, url, width, dark=False):
    context = browser.new_context(viewport={"width": width, "height": 780},
                                  color_scheme="dark" if dark else "light", locale="en-GB")
    page = context.new_page()
    page.set_default_timeout(10000)
    errors = []
    transmitted = []
    page.on("pageerror", lambda e: errors.append(str(e)))
    page.on("request", lambda r: transmitted.append(r.method) if r.method != "GET" else None)

    def visit(name):
        page.get_by_role("navigation").get_by_role("link", name=name, exact=True).click()
        expect(page.get_by_role("heading", level=1)).to_have_text("This week" if name == "Week" else name)
        assert page.evaluate("document.documentElement.scrollWidth <= innerWidth")

    def button(name):
        return page.get_by_role("button", name=name, exact=True)

    def click(name):
        button(name).first.click()

    def modal():
        return page.get_by_role("dialog")

    def log():
        return page.evaluate("JSON.parse(localStorage.getItem('fitness-five.v1'))")

    def wait_until(predicate):
        deadline = time.monotonic() + 30
        while not predicate():
            if time.monotonic() > deadline:
                raise TimeoutError("Expected condition was not met")
            page.wait_for_timeout(80)

    page.goto(url)
    expect(button("Start workout")).to_be_visible(timeout=30000)
    wait_until(lambda: page.evaluate("navigator.serviceWorker.controller?.state === 'activated'"))
    click("Change")
    page.get_by_label("Take it easy on my legs").check()
    expect(modal().get_by_text("Seated mobility", exact=True)).to_be_visible()
    expect(modal().get_by_text("Strength at home", exact=True)).to_have_count(0)
    page.get_by_label("Take it easy on my legs").uncheck()
    click("Close")
    click("Start workout")
    expect(modal().get_by_text("Seated march", exact=True)).to_be_visible()
    click("Pause movement")
    click("Play movement")
    click("Pause")
    click("Resume")
    click("Next")
    expect(modal().get_by_text("Shoulder rolls", exact=True)).to_be_visible()
    click("End and review")
    assert not log()["sessions"]
    click("I completed the full plan")
    click("Save 16:00 of activity")
    expect(page.get_by_text("Session complete", exact=True)).to_be_visible()
    assert log()["sessions"][0]["power"] == 5
    page.reload()
    expect(page.get_by_text("Session complete", exact=True)).to_be_visible()
    visit("Week")
    expect(page.get_by_text("16 active minutes")).to_be_visible()
    click("Undo")
    click("Remove")
    assert not log()["sessions"]
    click("Previous week")
    click("Next week")

    visit("Check-ins")
    click("Open check-in")
    click("Open timer")
    click("Start timer")
    expect(modal().get_by_text("Get ready")).to_be_visible()
    click("Cancel timer")
    click("Back to check-in")
    field = page.locator("#result")
    field.fill("999")
    click("Save result")
    expect(modal().get_by_role("alert")).to_contain_text("Enter 0 to 60")
    field.fill("13")
    click("Save result")
    expect(modal().get_by_role("heading",name="13 stands")).to_be_visible()
    field.fill("14")
    click("Update result")
    assert len(log()["results"]) == 1 and log()["results"][0]["value"] == 14
    click("Done")
    page.get_by_role("button", name="Seated reach").click()
    field.fill("3,5")
    click("±")
    click("Save result")
    expect(modal().get_by_role("heading",name="-3.5 cm")).to_be_visible()
    click("Done")
    click("Tests & reminders")
    page.locator("#interval").select_option("42")
    with page.expect_download() as downloaded:
        click("Download reminders")
    calendar = downloaded.value.path().read_text()
    assert calendar.count("BEGIN:VEVENT") == 5
    assert "chair" not in calendar and "13 stands" not in calendar
    click("Done")
    assert log()["interval"] == 42
    click("Settings")
    with page.expect_download() as exported:
        click("Export check-ins (CSV)")
    csv = exported.value.path().read_bytes()
    assert b",reach,-3.5,cm" in csv and b",chair,14,stands" in csv
    click("Erase local data")
    click("Erase")
    assert not log()["results"]
    click("Settings")
    page.locator("#import-checks").set_input_files({"name":"fitness.csv", "mimeType":"text/csv", "buffer":csv})
    expect(modal().get_by_text("Import 2 new results?")).to_be_visible()
    click("Import")
    assert len(log()["results"]) == 2
    print("  Session, checks, timer, reminders, CSV and persistence passed", flush=True)

    visit("Pause")
    click("Keep audio offline")
    expect(button("Audio saved offline")).to_be_visible(timeout=60000)
    context.set_offline(True)
    page.reload()
    expect(button("Listen & read").first).to_be_visible()
    check = page.evaluate("""async () => {
        const res = await fetch('ios/Fitness/Earward/sounds.m4a', {headers:{Range:'bytes=30-239'}})
        return [res.status,(await res.arrayBuffer()).byteLength]
    }""")
    assert check == [206,210], check
    for i, duration in enumerate([120,300,480]):
        page.locator(".episode").nth(i).get_by_role("button").click()
        expect(modal().get_by_role("button",name="Pause recording")).to_be_visible()
        wait_until(lambda: float(page.locator("#seek").input_value()) > 0.1)
        click("+15 s")
        wait_until(lambda: float(page.locator("#seek").input_value()) >= 15)
        modal().get_by_role("button", name="Pause recording").click()
        expect(modal().get_by_role("button",name="Play recording")).to_be_visible()
        assert int(page.locator("#seek").get_attribute("max")) == duration
        click("Close")
        click("Stop listening")
    page.reload()
    expect(button("Resume & read")).to_have_count(3)
    click("Settings")
    page.get_by_label("Earward meditations").uncheck()
    click("Close")
    expect(page.get_by_role("navigation").get_by_text("Pause")).to_have_count(0)
    visit("Today")
    expect(button("Start workout")).to_be_visible()
    print("  Offline reload, three recordings, range seeking, resume and opt-out passed", flush=True)
    assert not errors, errors
    assert not transmitted, transmitted
    context.close()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("url", nargs="?", default="http://127.0.0.1:8000/")
    parser.add_argument("--browser", choices=["chromium","webkit","both"], default="both")
    args = parser.parse_args()
    with sync_playwright() as pw:
        for name, width in [("chromium",1240),("webkit",375)]:
            if args.browser not in ("both",name):
                continue
            print(name, width, flush=True)
            browser = getattr(pw,name).launch()
            try:
                run(browser,args.url,width,dark=name=="webkit")
            finally:
                browser.close()
