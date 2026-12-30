use std::{cell::RefCell,rc::Rc,collections::BTreeMap};
pub type ConfigHandle = Rc<Store>;
pub struct Store { pub data: RefCell<Config> }
#[derive(Default)]
pub enum FilterMode { #[default] Whitelist, Blacklist }
#[derive(Default)]
pub struct Config {
    pub enabled: bool,
    pub mode: FilterMode,
    pub apps: Vec<String>,
    pub delays: BTreeMap<String,u32>,
    pub keep_alive_apps: Vec<String>,
    pub keep_alive_enabled: bool,
}
pub fn is_app_listed(apps: &[String], id: &str) -> bool {
    apps.iter().any(|a| a.eq_ignore_ascii_case(id))
}
impl Config {
    pub fn delay(&self, id: &str) -> f64 {
        f64::from(self.delays.get(&id.to_ascii_lowercase()).copied().unwrap_or(1).min(30)).max(0.05)
    }
}
#[test]
fn delay_bounds() {
    let mut c = Config::default();
    c.delays.insert("a".into(), 0);
    c.delays.insert("b".into(), 45);
    assert_eq!((c.delay("A"),c.delay("B"),c.delay("other")),(0.05,30.,1.));
}
