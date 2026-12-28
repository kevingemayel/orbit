/* Orbit screen help: People, the Employees app (records, talent, planning,
 * attendance, time off, payroll, expenses) and Recruitment's Applicants.
 *
 * One page per screen, keyed by the screen's menu action. js/app.js loads this
 * file the first time help is opened (loadScreenHelp) and renders a page with
 * screenHelpHTML. Plain English, written for someone doing the job for the
 * first time. Never an em dash.
 *
 * The shape of a page (every part except title and what is optional):
 *   title     the screen name as the menu shows it
 *   what      what the screen is for, in two to four sentences (HTML)
 *   when      [the situations in which you open it]
 *   how       [the numbered steps of one worked example, with what you should see]
 *   fields    [[label as on screen, what to enter and what it drives, "required" | "optional" | "auto"]]
 *   buttons   [[label as on screen, what pressing it does]]
 *   after     what saving or posting changes in the books and in other apps (HTML)
 *   links     [{ name, how, to: "menu.action" }]   to makes the name a link
 *   mistakes  [[the message or symptom exactly as shown, why it happens and the fix]]
 *   tips      [short extras worth knowing]
 * HTML inside the strings uses single-quoted attributes, for example
 * <span class='man-key'>Save</span> for a button name.
 */
orbitScreenHelp({

  "hr.emp": {
    title: "Employees",
    what: "An <b>employee</b> record holds one person who works for you: their private details, emergency contact, department, job, manager and bank details. Almost everything else in the Employees app hangs off it: contracts and payroll, time off, attendance, skills, certifications and expenses. Adding an employee does not give them a login to Orbit; that is done separately in Settings. The list shows everyone, with a <b>No contract</b> badge on active people payroll would skip.",
    when: [
      "Someone new joins, even before their contract terms are settled.",
      "A person's phone, address, bank account or manager changes.",
      "You are setting up Orbit and want to bring in the whole team at once with <span class='man-key'>Import</span>.",
      "Someone leaves and should disappear from pickers without losing their history.",
      "You want to see who is missing a running contract before a payroll run."
    ],
    how: [
      "Open <b>Employees &rsaquo; Employees &rsaquo; Employees</b> and click <span class='man-key'>New</span>. For this example, a clinic has hired a new receptionist.",
      "Type the first name and last name in the two boxes at the top. One of the two is enough to save.",
      "Under <b>Private information</b>, fill in the date of birth, nationality and <b>National ID</b>, then the personal email and phone.",
      "Under <b>Emergency contact</b>, enter the contact's name, relationship (for example <i>Parent</i>) and phone.",
      "Under <b>Employment</b>, choose the <b>Department</b> (for example <i>Front desk</i>), the <b>Job Position</b> (<i>Receptionist</i>) and the <b>Manager</b> they report to. Leave <b>Employee type</b> on <i>employee</i>.",
      "Set the <b>Hire date</b>, and type the <b>Bank account</b> so it appears in the payroll bank file. If you pay through WPS, also fill in <b>IBAN</b>, <b>WPS person ID</b> and <b>WPS routing code</b>.",
      "Click <span class='man-key'>Save</span>. You should see <i>Saved. Employee number EMP-0012</i> and the list again, with the new person marked <b>Active</b> and a red <b>No contract</b> badge.",
      "Open the person again. The <b>Employee number</b> now shows the next number, such as <i>EMP-0012</i>, and the top of the form has two counters: <b>Time Off</b> and <b>Contract</b>.",
      "Click the <b>Contract</b> counter (it shows 0). A new contract opens with this employee already chosen, ready for their pay terms."
    ],
    fields: [
      ["First name and Last name", "The two boxes at the top of the form. Orbit joins them into the name shown everywhere else. At least one is needed.", "required"],
      ["Photo and files", "The attachment area beside the name. A picture added here shows on the employee's card in the kanban and thumbnail views.", "optional"],
      ["Date of birth", "The employee's date of birth.", "optional"],
      ["Gender", "Male, Female or Other.", "optional"],
      ["Marital status", "Single, Married, Divorced or Widowed.", "optional"],
      ["Nationality", "Free text. It is searchable from the list.", "optional"],
      ["National ID", "The ID card or passport number. Searchable from the list.", "optional"],
      ["Personal email", "The employee's own address. A privacy export or erasure uses it when the employee has no work email.", "optional"],
      ["Personal phone", "Their mobile number. It is the number shown in the list's Phone column.", "optional"],
      ["Work email", "Their company address. It is exported in the payroll bank file, and My Work uses it to recognise the signed-in person.", "optional"],
      ["Work phone", "A desk or company phone.", "optional"],
      ["Home address", "Where they live.", "optional"],
      ["Contact name, Relationship, Contact phone", "Who to call in an emergency.", "optional"],
      ["Employee number", "Leave it empty on a new employee and Orbit gives the next number when you save. A department with a <b>Last employee number</b> gives the one after it. Otherwise Settings, Companies decides: the next in the employees' own list, such as EMP-0012, or the next auxiliary number of the ledger, for a company whose accountant numbers each person under Salaries payable. When the company numbers by department and the department has no run, the number stays empty for you to type. Changing the department later keeps the number. You can type or correct it; two people of one company cannot share a number.", "optional"],
      ["Department", "Where the person sits in your organisation. It drives the Department grouping and the headcount on Departments.", "optional"],
      ["Job Position", "Their role, from Job Positions. It drives the headcount on Job Positions.", "optional"],
      ["Manager", "Another employee they report to. It builds the org chart view of this list.", "optional"],
      ["Employee type", "employee, worker, contractor or intern. A label for your own use; payroll treats them all the same.", "optional"],
      ["Hire date", "The day they started. End of Service does not read it: it uses the contract's Start Date.", "optional"],
      ["Work location", "Free text, for example the branch or site.", "optional"],
      ["Bank account", "Printed in the Bank file a payslip run exports, and used in the WPS file when there is no IBAN.", "optional"],
      ["IBAN", "The bank IBAN written into the WPS salary file.", "optional"],
      ["WPS person ID", "The labour card or Ministry of Labour personal number, written into the WPS file.", "optional"],
      ["WPS routing code", "The routing or agent code of the employee's bank, for the WPS file.", "optional"],
      ["Status", "Active or Archived. Archived people are hidden from the pickers on Time Off, Allocations, Attendances, Expenses, the Roster, End of Service and new payslips.", "optional"],
      ["Notes", "Anything else worth keeping.", "optional"]
    ],
    buttons: [
      ["New", "Opens a blank employee form. Only shown to people allowed to manage the Employees app."],
      ["Import", "Opens a box where you paste one employee per line: First, Last, Work email, Phone, Department, Job title, separated by commas or tabs. Department and job are matched by name to ones that already exist; a name that does not match is left blank. The box counts the rows ready before you click <span class='man-key'>Import</span>."],
      ["Save", "Saves the record and returns to the list. A new employee gets the next employee number, shown in the message."],
      ["Discard", "Returns to the list without saving your changes."],
      ["Time Off (counter)", "Shown on a saved employee: how many time off requests they have. Clicking it opens the Time Off Requests list."],
      ["Contract (counter)", "How many contracts they have. With none, clicking it starts a new contract for this employee; otherwise it opens the Contracts list."],
      ["Select", "Tick rows to Export selected, Archive or Delete them. Archive is the safe choice for a leaver. Delete removes the person for good, and with them their contracts, payslips, time off, attendance, roster days, skills, certifications, onboarding items and appraisals."],
      ["List, Thumbnails, Kanban, Org chart", "The view buttons. Org chart draws the team from each person's Manager."],
      ["Filters", "Active, Archived, or Missing contract (active people with no running contract, who payroll would skip)."],
      ["Group By", "Group the list by Department or Job Position."],
      ["Export", "Downloads the list as a CSV file."]
    ],
    after: "An employee on their own changes nothing in the accounts. They become payable when they have a <b>running contract</b> on the Contracts screen. Their name then appears in the pickers of Time Off, Allocations, Attendances, the Roster, Planning, Skills, Certifications, Onboarding, Appraisals and Expenses, and approval rules can name them as the approver. Every create, change and delete of an employee is written to the Activity log. <b>Who can see this:</b> the Employees screens need the Employees (HR) module in the person's role (Settings, Roles &amp; Permissions), and New, Import and Delete need manage rights. At database level any member of the company can read employee records, so only give Orbit logins to people you trust with this personal data.",
    links: [
      { name: "Contracts", how: "Pay terms live on the contract, not on the employee. No running contract, no payslip.", to: "hr.contracts" },
      { name: "Departments", how: "Create departments first so you can choose them here.", to: "hr.dept" },
      { name: "Job Positions", how: "Create job positions first so you can choose them here.", to: "hr.jobs" },
      { name: "Time Off Requests", how: "Leave is recorded against the employee.", to: "hr.leaves" },
      { name: "Payslip Runs", how: "The Bank file and WPS SIF exports read the bank details from this record.", to: "hr.runs" },
      { name: "Privacy &amp; data requests", how: "Export or erase what you hold about one employee, found there by name or work email.", to: "settings.privacy" },
      { name: "Roles &amp; Permissions", how: "Controls who can open, and who can change, employee records.", to: "settings.roles" }
    ],
    mistakes: [
      ["Enter a first or last name", "Both name boxes are empty. Type at least one."],
      ["Nothing to import - paste some rows first.", "The Import box is empty. Paste the rows, one employee per line."],
      ["Import failed: (reason)", "The database refused the rows. Check each line has the columns in the right order, and no stray commas inside a value."],
      ["Department or job is blank after an import", "The name in the pasted row did not match an existing department or job position exactly. Create it, then set it on the employee."],
      ["An employee is still paid after you archived them", "Archiving hides a person from pickers but payroll reads running contracts, not employee status. Set their contract to Expired too."],
      ["Could not save: (reason)", "The database refused the change, for example because you lack rights to edit employees. The reason says which."]
    ],
    tips: [
      "Archive rather than delete a leaver: their payslips, leave and expenses keep pointing at a real record.",
      "The Missing contract filter is the quickest check before running payroll.",
      "Codes are worked out from how many employees exist, so a code can repeat after an employee has been deleted."
    ]
  },

  "hr.dept": {
    title: "Departments",
    what: "Departments describe how your business is organised, for example <i>Kitchen</i> and <i>Front of house</i>, or <i>Sales</i> under <i>Commercial</i>. A department can sit under another one and can have a manager. The list shows how many employees are in each, and can be drawn as a tree or an org chart.",
    when: [
      "Setting up the Employees app, before you add people.",
      "You open a new branch or team and want it in the structure.",
      "You want to see headcount by department at a glance."
    ],
    how: [
      "Open <b>Employees &rsaquo; Employees &rsaquo; Departments</b> and click <span class='man-key'>New</span>. For this example, a retailer is setting up its shop floor team.",
      "Type <i>Operations</i> in <b>Name</b> and click <span class='man-key'>Save</span>. You should see <i>Saved</i> and the department in the list with a <b>Headcount</b> of 0.",
      "Click <span class='man-key'>New</span> again, type <i>Shop floor</i>, and choose <i>Operations</i> as the <b>Parent department</b>.",
      "Choose the store manager in <b>Manager</b> and click <span class='man-key'>Save</span>.",
      "Click the tree view button. You should see <i>Shop floor</i> nested under <i>Operations</i>, with the manager's name beside it.",
      "Open an employee in Employees, set their <b>Department</b> to <i>Shop floor</i> and save. Back on Departments, the <b>Headcount</b> for Shop floor is now 1."
    ],
    fields: [
      ["Name", "The department name, for example Engineering or Site Operations.", "required"],
      ["Parent department", "The department this one sits under. Leave it on None for a top-level department.", "optional"],
      ["Manager", "The employee who runs the department. It shows in the list, the tree and the org chart.", "optional"],
      ["Last employee number", "The last number given in this department, for a company that numbers people by where they work. With <i>1012020</i> here, the next new employee of the department gets <i>1012021</i> and the field moves on to it. A number someone already holds, in any company of the group, is passed over, so two departments can share one run. Leave it empty to number the department like the rest of the company.", "optional"],
      ["Headcount", "In the list only: how many employees have this department.", "auto"]
    ],
    buttons: [
      ["New", "Opens the New department box."],
      ["Save", "Saves the department and closes the box."],
      ["Cancel", "Closes the box without saving."],
      ["Delete", "Shown when editing. Refused while employees or sub-departments still use it; otherwise asks you to confirm, then deletes."],
      ["Tree, Org chart", "View buttons that draw departments under their parents."],
      ["Select, Export", "Export selected rows, or the whole list, as a CSV file."]
    ],
    after: "Departments change nothing in the accounts. They are chosen on employees and on job positions, and drive the Department grouping on those lists.",
    links: [
      { name: "Employees", how: "Each employee can belong to one department.", to: "hr.emp" },
      { name: "Job Positions", how: "A job position can belong to a department.", to: "hr.jobs" }
    ],
    mistakes: [
      ["Name required", "The Name box is empty. Type the department name."],
      ["(number) employee(s) are in this department. Reassign them first.", "You tried to delete a department people still belong to. Open those employees, change their department, then delete."],
      ["This department has sub-departments. Remove them first.", "Other departments name this one as their parent. Delete them, or give them a different parent, first."]
    ],
    tips: [
      "Keep the tree shallow: two levels is usually enough for a small business."
    ]
  },

  "hr.jobs": {
    title: "Job Positions",
    what: "A <b>job position</b> is a role you employ people in, such as <i>Chef de partie</i>, <i>Dental nurse</i> or <i>Site foreman</i>. Employees are given a position, and applicants in Recruitment are matched to one. The list counts how many employees hold each role. The same screen is in both the Employees and the Recruitment menus.",
    when: [
      "Setting up the Employees app, so you can choose roles on employee records.",
      "You start hiring for a new role and want applicants filed against it.",
      "You want a headcount by role."
    ],
    how: [
      "Open <b>Employees &rsaquo; Employees &rsaquo; Job Positions</b> (or <b>Recruitment &rsaquo; Job Positions</b>) and click <span class='man-key'>New</span>. For this example, an office is hiring an accounts assistant.",
      "Type <i>Accounts assistant</i> in <b>Job title</b>.",
      "Choose <i>Finance</i> in <b>Department</b>.",
      "Click <span class='man-key'>Save</span>. You should see <i>Saved</i> and the position in the list with a <b>Headcount</b> of 0.",
      "In Recruitment, open an applicant and choose <i>Accounts assistant</i> as their <b>Job position</b>.",
      "When you hire someone, set <b>Job Position</b> on their employee record. The <b>Headcount</b> here goes up to 1."
    ],
    fields: [
      ["Job title", "The name of the role, for example Facade Engineer or Project Manager.", "required"],
      ["Department", "The department the role belongs to. It drives the Department grouping of this list.", "optional"],
      ["Headcount", "In the list only: how many employees hold the position.", "auto"]
    ],
    buttons: [
      ["New", "Opens the New job position box."],
      ["Save", "Saves and closes the box."],
      ["Cancel", "Closes without saving."],
      ["Delete", "Shown when editing. Refused while any employee holds the position; otherwise asks you to confirm."],
      ["Group By", "Group positions by Department."],
      ["Select", "Tick rows to export or delete several at once."],
      ["Export", "Downloads the list as a CSV file."]
    ],
    after: "Job positions change nothing in the accounts. They appear in the Job Position picker on employees and the Job position picker on applicants.",
    links: [
      { name: "Employees", how: "Each employee can hold one job position.", to: "hr.emp" },
      { name: "Applicants", how: "Applicants are filed against the position they applied for.", to: "rec.applicants" },
      { name: "Departments", how: "Create departments first to group roles by them.", to: "hr.dept" }
    ],
    mistakes: [
      ["Name required", "The Job title box is empty. Type the role name."],
      ["(number) employee(s) hold this position. Reassign them first.", "People still have this role. Change their Job Position on the employee record, then delete."]
    ],
    tips: [
      "Moving an applicant to Hired does not create an employee or fill the headcount: add the person in Employees."
    ]
  },
  "hr.contracts": {
    title: "Contracts",
    what: "A <b>contract</b> holds how one employee is paid: their wage, their standard days and hours, and how the pay is worked out. <b>Paid from</b> gives two ways: a <b>Salary structure</b> builds the payslip from salary heads, and a <b>Time sheet</b> builds it from the in and out time of each day, with that person's own shift, overtime and lateness. Payroll only pays people whose contract is <b>Running</b>, and each employee can have only one running contract at a time (time sheet contracts may follow one another when their dates do not meet). End of Service reads the contract's start date and wage.",
    when: [
      "A new employee's pay terms are agreed.",
      "Someone gets a pay rise: expire the old contract and start a new running one, so the history is kept.",
      "You are setting up Orbit and many employees have no contract yet: use <span class='man-key'>Create for all</span>.",
      "Someone leaves: set their contract to Expired so payroll stops paying them."
    ],
    how: [
      "Open <b>Employees &rsaquo; Employees &rsaquo; Contracts</b> and click <span class='man-key'>New</span>. For this example, a restaurant is putting a line cook on a monthly wage of 2,600.",
      "Choose the cook in <b>Employee</b>.",
      "Choose <i>Standard Staff</i> (or your own structure) in <b>Salary Structure</b>.",
      "Type 2600 in <b>Monthly Wage</b>. Leave <b>Working Days / month</b> on 26 and <b>Daily Hours</b> on 8: that makes a day rate of 100 and an hourly rate of 12.50.",
      "Leave <b>Overtime Multiplier</b> on 1.25, so an overtime hour pays 15.63.",
      "Set <b>Start Date</b> to the first day of work and leave <b>End Date</b> blank for an open-ended contract.",
      "Change <b>Status</b> to <i>Running</i> and click <span class='man-key'>Save</span>. You should see <i>Saved</i> and the contract in the list with a green <b>Running</b> badge.",
      "Open Employees: the cook no longer has the <b>No contract</b> badge, and the next payslip run will include them.",
      "To pay someone from the time clock instead, choose <i>Time sheet</i> in <b>Paid from</b>. For this example, a workshop pays a machinist 1,300 a month over 26 days of 8 hours: choose <i>A month</i> in <b>Wage is</b>, pick their <b>Shift</b>, and leave <b>Overtime</b> and <b>Lateness</b> on <i>From the wage</i>.",
      "Read the grey line at the bottom. It says what the contract pays in words, for example <i>1,300.00 a month over 26 days (50.00 a day). Overtime 6.25 an hour</i>, and changes as you type. The multiplier is 1 here; with 1.25 an overtime hour shows 7.81."
    ],
    fields: [
      ["Employee", "Who the contract is for. Opening a contract from an employee's Contract counter fills this in.", "required"],
      ["Paid from", "Salary structure, or Time sheet. It decides which of the fields below are shown.", "optional"],
      ["Salary Structure", "Shown for a salary structure. The set of salary heads used to work out the payslip. A running contract cannot be saved without one.", "optional"],
      ["Wage is", "Time sheet only. A month: the full wage less absent days. A day worked: only the days worked are paid, holidays are not.", "optional"],
      ["Shift", "Time sheet only. The hours, work days and grace this person is compared with. A running time sheet contract needs one.", "optional"],
      ["Overtime", "Time sheet only. From the wage (hour rate x multiplier), a set amount an hour, or not paid.", "optional"],
      ["Lateness", "Time sheet only. What an hour late or left early takes off: the hour rate, a set amount, or nothing.", "optional"],
      ["Hours are counted", "Time sheet only. Apart: staying late is overtime, coming late is a deduction. Net: each day's hours less the shift's hours, plus or minus, at the overtime rate.", "optional"],
      ["Early arrival", "Time sheet only. Whether time before the shift starts counts as overtime.", "optional"],
      ["Left out of the hour rate", "Time sheet only. Part of a monthly wage, such as a transport allowance, left out when working out what an hour is worth. It does not change the day rate.", "optional"],
      ["Round the pay to", "Time sheet only. 1 pays whole units of money, 0 pays to the cent. The difference shows as a Rounding line.", "optional"],
      ["Monthly Wage", "The basic monthly salary, or the Day Rate when the wage is a day worked, in the company currency. The day rate is this divided by working days, and the hourly rate is the day rate divided by daily hours. A running contract needs more than 0.", "optional"],
      ["Status", "Draft, Running or Expired. Only Running contracts are picked up by payroll runs. Nothing changes the status on its own: an End Date passing does not expire a contract.", "optional"],
      ["Working Days / month", "Standard paid days in a month, used for the day rate and to prorate basic pay. Also the days paid when the employee has no attendance in a pay period. Blank or 0 is saved as 26.", "optional"],
      ["Daily Hours", "Standard hours in a day, used for the hourly rate and the expected hours behind overtime and undertime. Blank or 0 is saved as 8.", "optional"],
      ["Overtime Multiplier", "Overtime pay is overtime hours x hourly rate x this number, for example 1.25, 1.5 or 2, unless the overtime salary head sets its own multiplier. Blank or 0 is saved as 1.25.", "optional"],
      ["Start Date", "When the contract begins. End of Service counts years of service from this date and cannot work without it.", "optional"],
      ["End Date", "When the contract ends. Leave it blank if open-ended. A payslip run skips a running contract whose end date is before the start of the pay period.", "optional"],
      ["Payslips (counter)", "On a saved contract: how many payslips were made from it. Clicking it opens the Payslips list.", "auto"]
    ],
    buttons: [
      ["New", "Opens a blank contract, set to Draft with 26 days, 8 hours and a 1.25 multiplier."],
      ["Create for all", "Makes a starting contract for every active employee who has no running contract. Choose a <b>Salary structure</b>, a <b>Default monthly wage</b> and whether to <b>Set to</b> Draft (set wages later) or Running (pay now), then click <span class='man-key'>Create</span>. Each contract starts today with 26 days, 8 hours and a 1.25 multiplier."],
      ["Save", "Saves the contract and returns to the list, after the running-contract checks."],
      ["Discard", "Returns to the list without saving."],
      ["Delete", "Shown on a saved contract to people who can manage the app. Asks you to confirm, then deletes it for good. Payslips already made from it stay."],
      ["Filters", "Running, or Draft."],
      ["Group By", "Group contracts by what they are paid from."],
      ["Select", "Tick rows to export or delete several contracts."]
    ],
    after: "A contract posts nothing to the ledger. Once it is <b>Running</b>, <b>Generate payslips</b> on a payslip run creates a payslip from it, and the wage of every running contract (a day rate times its working days) is counted as monthly payroll in the Cash Flow Forecast and the Cockpit. End of Service reads the start date and wage.",
    links: [
      { name: "Employees", how: "The Missing contract filter lists active people with no running contract.", to: "hr.emp" },
      { name: "Salary Structures", how: "The structure chosen here decides which salary heads build the payslip.", to: "hr.struct" },
      { name: "Payslip Runs", how: "Generating a run makes one payslip per running contract.", to: "hr.runs" },
      { name: "End of Service", how: "Gratuity is worked out from this contract's start date and wage.", to: "hr.eos" },
      { name: "Cash Flow Forecast", how: "Running wages are counted as a payroll outflow at each month end.", to: "rep.cashfwd" }
    ],
    mistakes: [
      ["Pick an employee", "The Employee field is on None. Choose who the contract is for."],
      ["A running contract needs a salary structure - payroll would pay nothing without it.", "Status is Running but Salary Structure is None. Choose a structure, or save as Draft."],
      ["A time sheet contract needs a shift, so Orbit knows the hours to compare with.", "Status is Running and Paid from is Time sheet, but Shift is None. Choose a shift, or create one under Attendances, Shifts."],
      ["Type the amount an hour, or choose another option.", "Overtime or Lateness is on A set amount an hour with no amount. Type it, or pick From the wage."],
      ["The end date is before the start date.", "Correct one of the two dates."],
      ["This employee already has a running contract for these dates. Give the old one an end date before this one starts, or set it to Expired.", "Two time sheet contracts would both pay the same days. When terms change on the 16th, end the old contract on the 15th and start the new one on the 16th: the month gets one payslip for each part."],
      ["A running contract needs a wage above 0.", "Status is Running but Monthly Wage is 0. Enter the wage, or save as Draft."],
      ["This employee already has a running contract. Set the old one to Expired first.", "One running contract per employee, or payroll would pay them twice. Open the old contract, set it to Expired, save, then save this one."],
      ["Running contracts need a structure and a wage above 0. Use Draft, or set both.", "In Create for all you chose Running without a structure or a wage. Fill both in, or choose Draft."],
      ["A leaver is still being paid", "Their contract is still Running. Setting an End Date alone does not stop payroll unless the date is before the pay period. Set Status to Expired."]
    ],
    tips: [
      "For a pay rise, expire the old contract and create a new one rather than editing the wage, so earlier payslips still match the contract they came from.",
      "Create for all also adds a contract for someone whose only contract is a draft, so check the Draft filter afterwards."
    ]
  },

  "hr.skills": {
    title: "Skills",
    what: "The list of skills your business tracks, such as <i>Food hygiene</i>, <i>Forklift</i>, <i>Arabic</i> or <i>Excel</i>, each with an optional category. This screen only defines the skills; who has each one, and at what level, is recorded on Employee Skills.",
    when: [
      "Before recording what your people can do on Employee Skills.",
      "You start needing a new capability, for example a language for a new market."
    ],
    how: [
      "Open <b>Employees &rsaquo; Talent &rsaquo; Skills</b> and click <span class='man-key'>New</span>. For this example, a retailer tracks what its shop staff can do.",
      "Type <i>Visual merchandising</i> in <b>Skill name</b> and <i>Retail</i> in <b>Category</b>.",
      "Click <span class='man-key'>Save</span>. You should see <i>Saved</i> and the skill in the list.",
      "Add <i>Cash handling</i> and <i>Stock counting</i> the same way, also in <i>Retail</i>.",
      "Click <span class='man-key'>Group By</span> and choose <b>Category</b>. You should see all three under <i>Retail</i>."
    ],
    fields: [
      ["Skill name", "What the skill is called. Left empty, it is saved as <i>Skill</i>.", "optional"],
      ["Category", "A grouping of your choice, for example Technical, Trade or Safety.", "optional"]
    ],
    buttons: [
      ["New", "Opens the New skill box."],
      ["Save", "Saves and closes the box."],
      ["Cancel", "Closes without saving."],
      ["Delete", "Shown when editing. After you confirm, deletes the skill and removes it from every employee who had it."],
      ["Group By", "Group skills by Category."]
    ],
    after: "Nothing changes in the accounts. Saved skills appear in the Skill picker on Employee Skills.",
    links: [
      { name: "Employee Skills", how: "Records who has each skill and at what level.", to: "hr.empskills" }
    ],
    mistakes: [
      ["A skill called Skill appears in the list", "It was saved with an empty Skill name. Open it and type the real name."],
      ["An employee's skill vanished", "The skill was deleted, which removes it from every employee who had it; the confirmation says so. Recreate the skill and add it to them again."]
    ],
    tips: [
      "Keep names short and consistent, so search on Employee Skills finds everyone with the skill."
    ]
  },

  "hr.empskills": {
    title: "Employee Skills",
    what: "Who has which skill, and at what level: Beginner, Intermediate, Advanced or Expert. Each row links one employee to one skill from the Skills list. Group the list by skill to find, for example, everyone who can run the coffee machine, or by employee to see one person's profile.",
    when: [
      "A new starter has been assessed, or someone finishes training.",
      "You need to find who can cover a task that needs a particular skill."
    ],
    how: [
      "Make sure the skill exists on <b>Employees &rsaquo; Talent &rsaquo; Skills</b>. For this example, a cafe wants to record that a new barista is good with latte art.",
      "Open <b>Employees &rsaquo; Talent &rsaquo; Employee Skills</b> and click <span class='man-key'>New</span>.",
      "Choose the barista in <b>Employee</b> and <i>Latte art</i> in <b>Skill</b>.",
      "Choose <i>Advanced</i> in <b>Level</b>.",
      "Click <span class='man-key'>Save</span>. You should see <i>Saved</i> and a row with the employee, the skill and an <b>advanced</b> badge.",
      "Click <span class='man-key'>Group By</span> and choose <b>Skill</b>. Everyone with Latte art is listed together."
    ],
    fields: [
      ["Employee", "The person who has the skill. The picker lists all employees, archived ones included.", "required"],
      ["Skill", "One skill from the Skills list.", "required"],
      ["Level", "Beginner, Intermediate, Advanced or Expert. A new row starts on Intermediate.", "optional"]
    ],
    buttons: [
      ["New", "Opens the Add employee skill box."],
      ["Save", "Saves and closes the box."],
      ["Cancel", "Closes without saving."],
      ["Delete", "Shown when editing. Deletes the row after you confirm."],
      ["Group By", "Group by Employee or by Skill."]
    ],
    after: "Nothing changes in the accounts or in other apps. It is a record for finding and developing people.",
    links: [
      { name: "Skills", how: "Define the skills before recording them here.", to: "hr.skills" },
      { name: "Certifications", how: "For qualifications with an expiry date, record a certification instead.", to: "hr.certs" }
    ],
    mistakes: [
      ["Add skills first (Talent > Skills)", "There are no skills to choose from. Create them on the Skills screen, then come back."],
      ["One of the choices is empty or invalid. Pick it again from the list.", "There are no employees yet, so the Employee picker is empty. Add employees first."]
    ],
    tips: [
      "Recording the same skill twice for a person is allowed, so edit the existing row when someone improves rather than adding another."
    ]
  },

  "hr.certs": {
    title: "Certifications",
    what: "Qualifications, licences and tickets that have an issue and an expiry date, such as a first aid certificate, a driving licence or a work permit. The list is sorted by expiry and flags any certificate that has <b>expired</b>, or that expires within 60 days as <b>soon</b>. Expiry dates also appear on the Calendar.",
    when: [
      "Someone passes a course or renews a licence.",
      "Before rostering or sending someone on a job that needs a valid ticket.",
      "Once a month, to check the Expiring/expired filter and book renewals."
    ],
    how: [
      "Open <b>Employees &rsaquo; Talent &rsaquo; Certifications</b> and click <span class='man-key'>New</span>. For this example, a contractor records a scaffolder's safety card.",
      "Choose the scaffolder in <b>Employee</b>.",
      "Type <i>Scaffold inspection card</i> in <b>Certificate</b> and the body that issued it in <b>Authority</b>.",
      "Set <b>Issued</b> to the date on the card and <b>Expiry</b> to its end date.",
      "Click <span class='man-key'>Save</span>. You should see <i>Saved</i> and the row in the list, sorted by expiry.",
      "If the expiry is within 60 days, you should see an orange <b>soon</b> flag beside the date; if it has passed, a red <b>expired</b> flag.",
      "Open <b>Calendar</b>. On the expiry date you should see <i>Cert expires: Scaffold inspection card</i> with the employee's name."
    ],
    fields: [
      ["Employee", "Who holds the certificate. The picker lists all employees.", "required"],
      ["Certificate", "What the certificate is. Left empty, it is saved as <i>Certificate</i>.", "optional"],
      ["Authority", "Who issued it.", "optional"],
      ["Issued", "The issue date.", "optional"],
      ["Expiry", "The expiry date. It drives the soon and expired flags, the Expiring/expired filter and the Calendar entry. Leave it blank for a certificate that never expires.", "optional"]
    ],
    buttons: [
      ["New", "Opens the New certification box."],
      ["Save", "Saves and closes the box."],
      ["Cancel", "Closes without saving."],
      ["Delete", "Shown when editing. Deletes it after you confirm."],
      ["Filters", "Expiring/expired: certificates past their expiry or within 60 days of it."],
      ["Group By", "Group by Employee."]
    ],
    after: "Nothing changes in the accounts. Each expiry date appears on the Calendar and Agenda screens as <i>Cert expires</i>. Orbit does not send an email or notification when a certificate is about to expire, so the filter and the Calendar are your reminder.",
    links: [
      { name: "Calendar", how: "Shows each certificate's expiry on its date.", to: "cal.month" },
      { name: "Employee Skills", how: "For abilities without an expiry date.", to: "hr.empskills" }
    ],
    mistakes: [
      ["A certificate shows no flag although it has lapsed", "The Expiry date is blank. Open it and enter the date."],
      ["One of the choices is empty or invalid. Pick it again from the list.", "There are no employees yet. Add employees first."]
    ],
    tips: [
      "When a certificate is renewed, edit the dates on the same row, or add a new row and delete the old one, so the list does not show a stale expired flag."
    ]
  },

  "hr.onboard": {
    title: "Onboarding",
    what: "A checklist of tasks for people joining or leaving: issuing a uniform, signing the contract, setting up email, returning a laptop. Each item belongs to one employee, is marked <b>Onboarding</b> or <b>Offboarding</b>, can have a due date, and is Open or Done. Open items past their due date are flagged <b>overdue</b>.",
    when: [
      "Someone new is starting and you want nothing missed in their first week.",
      "Someone is leaving and equipment, access and paperwork must be dealt with.",
      "You want to see every open joining or leaving task across the team."
    ],
    how: [
      "Open <b>Employees &rsaquo; Talent &rsaquo; Onboarding</b> and click <span class='man-key'>New</span>. For this example, an office welcomes a new sales assistant.",
      "Choose the sales assistant in <b>Employee</b> and leave <b>Kind</b> on <i>Onboarding</i>.",
      "Type <i>Set up email and laptop</i> in <b>Task</b> and set the <b>Due date</b> to their first day.",
      "Leave <b>Status</b> on <i>Open</i> and click <span class='man-key'>Save</span>. You should see <i>Saved</i> and the item with <b>open</b> in the Done column.",
      "Add <i>Sign contract</i> and <i>Health and safety induction</i> the same way.",
      "When a task is finished, open it, set <b>Status</b> to <i>Done</i> and save. You should see a green <b>Done</b> badge.",
      "Click <span class='man-key'>Filters</span> and choose <b>Open</b> to see only what is left."
    ],
    fields: [
      ["Employee", "Whose checklist the task is on. The picker lists all employees.", "required"],
      ["Kind", "Onboarding (joining) or Offboarding (leaving).", "optional"],
      ["Due date", "When it should be done. An open task past this date shows an overdue flag.", "optional"],
      ["Task", "What needs doing, for example Issue PPE or Return laptop. Left empty, it is saved as <i>Task</i>.", "optional"],
      ["Status", "Open or Done.", "optional"]
    ],
    buttons: [
      ["New", "Opens the New checklist item box."],
      ["Save", "Saves and closes the box."],
      ["Cancel", "Closes without saving."],
      ["Delete", "Shown when editing. Deletes it after you confirm."],
      ["Filters", "Open, Onboarding or Offboarding."],
      ["Group By", "Group by Employee or by Kind."]
    ],
    after: "Nothing changes in the accounts or in other apps. Orbit does not create the tasks for you when an employee is added; add each one here.",
    links: [
      { name: "Employees", how: "Each checklist item belongs to an employee.", to: "hr.emp" },
      { name: "Contracts", how: "Offboarding usually ends with setting the contract to Expired.", to: "hr.contracts" }
    ],
    mistakes: [
      ["One of the choices is empty or invalid. Pick it again from the list.", "There are no employees yet. Add the employee first."],
      ["A task shows overdue although it was done", "Its Status is still Open. Open it, set Status to Done and save."]
    ],
    tips: [
      "Group by Employee to see one person's whole checklist on one screen."
    ]
  },

  "hr.appraisals": {
    title: "Appraisals",
    what: "Performance reviews: for one employee and one period, a rating from 1 to 5 and written notes on strengths and areas to improve. A review is a <b>Draft</b> while it is being written and <b>Done</b> once it is finished; a done review is locked until someone reopens it.",
    when: [
      "Twice a year, or at the end of probation, when a manager reviews someone.",
      "You want a written record of feedback given, rather than relying on memory."
    ],
    how: [
      "Open <b>Employees &rsaquo; Talent &rsaquo; Appraisals</b> and click <span class='man-key'>New</span>. For this example, a clinic's practice manager reviews a dental nurse for the first half of the year.",
      "Choose the nurse in <b>Employee</b>. <b>Date</b> already shows today.",
      "Type <i>2026 H1</i> in <b>Period</b> and the reviewer's role, <i>Practice manager</i>, in <b>Manager</b>.",
      "Set <b>Rating (1-5)</b> to 4.",
      "Write in <b>Strengths</b> and <b>Areas to improve</b>.",
      "Click <span class='man-key'>Save</span>. You should see <i>Saved</i>, and the form stays open with a <span class='man-key'>Mark done</span> button now showing.",
      "After discussing it with the nurse, click <span class='man-key'>Mark done</span>. You should see <i>Marked done</i>, the stage move to <b>Done</b>, and every field locked.",
      "Back on the list, the row shows four stars and a green <b>Done</b> badge."
    ],
    fields: [
      ["Employee", "Who is being reviewed. Locked once the review is done.", "required"],
      ["Date", "The date of the review. Starts as today; the list is sorted by it, newest first.", "optional"],
      ["Period", "The period covered, for example 2026 H1.", "optional"],
      ["Rating (1-5)", "The overall score, shown as stars in the list. A new review starts on 3.", "optional"],
      ["Manager", "Free text: who carried out the review.", "optional"],
      ["Strengths", "What the person does well.", "optional"],
      ["Areas to improve", "What they should work on.", "optional"]
    ],
    buttons: [
      ["New", "Opens a blank review."],
      ["Save", "Saves the review and keeps it open."],
      ["Discard", "Returns to the list without saving."],
      ["Mark done", "Shown on a saved draft. Saves your changes and marks the review Done, which locks it."],
      ["Reopen", "Shown on a done review. Puts it back to Draft so it can be changed."],
      ["Delete", "Shown on a saved review to people who can manage the app. Asks you to confirm, then deletes it."],
      ["Filters", "Draft or Done."],
      ["Group By", "Group by Employee, to see one person's reviews over time."]
    ],
    after: "Nothing changes in the accounts or in other apps. Appraisals are personal data: anyone who can open the Employees app can read them.",
    links: [
      { name: "Employees", how: "Each review belongs to one employee.", to: "hr.emp" },
      { name: "Employee Skills", how: "Record a skill level change agreed in the review.", to: "hr.empskills" }
    ],
    mistakes: [
      ["Save failed", "The change to an existing review was refused, for example because you lack rights to edit it."],
      ["The fields cannot be changed", "The review is Done. Click Reopen first."]
    ],
    tips: [
      "Use the same Period wording every cycle (2026 H1, 2026 H2) so reviews sort and search cleanly."
    ]
  },
  "hr.planning": {
    title: "Planning",
    what: "Planning is a list of individual shifts: a date, start and end times, hours, a role, optionally a project, and the person doing it. A shift with nobody assigned is an <b>open shift</b>, a slot you still need to fill. Each shift is a Draft or Published. Shifts also appear on the Calendar.",
    when: [
      "Planning next week's cover for a shop, a clinic or a site team.",
      "You know a slot needs filling but not yet by whom: save it as an open shift.",
      "You want to see all planned work for one person, one role or one project."
    ],
    how: [
      "If you reuse the same shift patterns, create them first on <b>Employees &rsaquo; Planning &rsaquo; Shift Templates</b>. For this example, a contractor plans an installer for a fit-out project.",
      "Open <b>Employees &rsaquo; Planning &rsaquo; Planning</b> and click <span class='man-key'>New</span>.",
      "In <b>From template</b>, choose <i>Day shift</i>. You should see Role, Start, End and Hours fill in from the template.",
      "Choose the installer in <b>Assignee</b>, or leave it on <i>Open shift</i> if nobody is picked yet.",
      "Choose the project in <b>Project</b> and set the <b>Date</b>.",
      "Set <b>Status</b> to <i>Published</i> and click <span class='man-key'>Save</span>. You should see <i>Saved</i> and the shift in the list with a green <b>Published</b> badge.",
      "Click <span class='man-key'>Filters</span> and choose <b>Open shifts</b> to see slots nobody has taken yet; they show an orange <b>OPEN</b> flag.",
      "Open <b>Calendar</b>. On that date you should see <i>Shift:</i> with the person and role."
    ],
    fields: [
      ["From template", "Only shown once you have shift templates. Choosing one copies its role, start, end and hours into the form.", "optional"],
      ["Assignee", "Who works the shift. Leave it on Open shift for an unassigned slot. The picker lists all employees.", "optional"],
      ["Role", "What the person does on this shift, for example Installer or Barista.", "optional"],
      ["Project", "An active project the shift belongs to. Used for the Project grouping only.", "optional"],
      ["Date", "The day of the shift. Starts as today.", "optional"],
      ["Start and End", "Plain text times, for example 08:00 and 17:00. They are not checked or used to work out hours.", "optional"],
      ["Hours", "The hours of the shift. Type them yourself; they are not calculated from Start and End.", "optional"],
      ["Status", "Draft or Published. Published is a label on the list: Orbit does not notify the employee.", "optional"]
    ],
    buttons: [
      ["New", "Opens the New shift box."],
      ["Save", "Saves and closes the box."],
      ["Cancel", "Closes without saving."],
      ["Delete", "Shown when editing. Deletes the shift after you confirm."],
      ["Filters", "Open shifts, Published or Draft."],
      ["Group By", "Group by Assignee, Role or Project."]
    ],
    after: "Nothing changes in the accounts, in payroll or in project costs. Planned shifts appear on the Calendar and Agenda. Payroll pays from attendance and contracts, not from planned shifts, and Planning is separate from the Roster screen.",
    links: [
      { name: "Shift Templates", how: "Reusable role and times you load into a shift.", to: "hr.shifttmpl" },
      { name: "Calendar", how: "Each planned shift shows on its date.", to: "cal.month" },
      { name: "Projects", how: "A shift can be tagged with an active project.", to: "proj.list" },
      { name: "Week planner", how: "A weekly grid of named shifts per person, per day.", to: "hr.rosterweek" }
    ],
    mistakes: [
      ["Hours do not match the times", "Hours are typed, not worked out. Correct the Hours box."],
      ["A project is missing from the picker", "Only active projects are listed."]
    ],
    tips: [
      "Save shifts as Draft while you juggle the week, then switch them to Published so the list shows what is final."
    ]
  },

  "hr.shifttmpl": {
    title: "Shift Templates",
    what: "Reusable shift patterns for the Planning screen: a name, a role, start and end times and hours. Choosing a template in a new planned shift fills in those details, so a week of shifts is quick to enter.",
    when: [
      "You plan the same kinds of shift again and again, such as Opening, Closing or Night.",
      "Before you start using the Planning screen."
    ],
    how: [
      "Open <b>Employees &rsaquo; Planning &rsaquo; Shift Templates</b> and click <span class='man-key'>New</span>. For this example, a bakery sets up its early shift.",
      "Type <i>Early bake</i> in <b>Name</b> and <i>Baker</i> in <b>Role</b>.",
      "Type <i>04:00</i> in <b>Start</b> and <i>12:00</i> in <b>End</b>.",
      "Type 7.5 in <b>Hours</b>, allowing for a half-hour break.",
      "Click <span class='man-key'>Save</span>. You should see <i>Saved</i> and the template in the list with <i>04:00 - 12:00</i> and 7.5 hours.",
      "On Planning, click <span class='man-key'>New</span> and choose <i>Early bake</i> in <b>From template</b>. You should see the role, times and hours fill in."
    ],
    fields: [
      ["Name", "What the pattern is called. Left empty, it is saved as <i>Shift</i>.", "optional"],
      ["Role", "The role copied into a planned shift, for example Installer or Foreman.", "optional"],
      ["Start", "Start time as text. A new template starts at 08:00.", "optional"],
      ["End", "End time as text. A new template starts at 17:00.", "optional"],
      ["Hours", "Hours copied into a planned shift. Not worked out from the times. Blank or 0 is saved as 8.", "optional"]
    ],
    buttons: [
      ["New", "Opens the New shift template box."],
      ["Save", "Saves and closes the box."],
      ["Cancel", "Closes without saving."],
      ["Delete", "Shown when editing. Deletes it after you confirm. Shifts already planned from it are not changed."]
    ],
    after: "Nothing changes anywhere until you use the template on Planning. A template is copied, not linked: editing it later does not change shifts already planned.",
    links: [
      { name: "Planning", how: "Where templates are used, through the From template picker.", to: "hr.planning" },
      { name: "Shifts", how: "A different list, used by the Roster grid.", to: "hr.shifts" }
    ],
    mistakes: [
      ["A template does not appear on the Roster", "Shift templates feed Planning only. The Roster uses the Shifts screen."]
    ],
    tips: [
      "Put the break into Hours, since Planning has no break field."
    ]
  },

  "hr.labour": {
    title: "Labour standards",
    what: "Targets for how hard your labour should work, per <b>daypart</b> (breakfast, lunch, afternoon, evening, late) and optionally per store: the sales one labour hour should bring in, and the minimum crew you never go below. It is a reference table for managers planning a shift-based business such as a restaurant or shop. The same screen is in the Kitchen menu and the Employees menu.",
    when: [
      "Setting up a food or retail business, to write down your staffing rules for each part of the day.",
      "You change your targets, for example after a menu change or a new store opening."
    ],
    how: [
      "If you run more than one site, make sure your stores exist in <b>Kitchen &rsaquo; Estate &rsaquo; Stores</b>. For this example, a burger restaurant sets its lunch target.",
      "Open <b>Kitchen &rsaquo; Planning &rsaquo; Labour standards</b> and click <span class='man-key'>New</span>.",
      "Choose <i>Lunch</i> in <b>Daypart</b> and the high street store in <b>Store</b>.",
      "Set <b>From</b> to 11:30 and <b>To</b> to 15:00.",
      "Type 90 in <b>Target sales per labour hour</b>: each paid hour worked should bring in 90 of sales.",
      "Type 3 in <b>Minimum staff</b> and <i>Crew</i> in <b>Role</b>. Leave <b>Active</b> on Yes.",
      "Click <span class='man-key'>Save</span>. You should see <i>Saved</i> and a row showing Lunch, the store, 11:30 to 15:00, 90.00 and 3.",
      "Compare it with that day's lunch forecast on <b>Sales forecast</b>: 1,800 forecast at 90 an hour is 20 labour hours, and never fewer than 3 people on."
    ],
    fields: [
      ["Daypart", "Breakfast, Lunch, Afternoon, Evening or Late.", "required"],
      ["Store", "The store the standard is for. Leave it on (none) for one standard across all stores. Only active stores are listed.", "optional"],
      ["From and To", "The times the daypart covers.", "optional"],
      ["Target sales per labour hour", "How much revenue one labour hour should produce.", "optional"],
      ["Minimum staff", "The smallest crew for the daypart, whatever the sales. Starts at 1. It cannot be left empty.", "required"],
      ["Role", "Which role the minimum refers to, for example Crew or Cook.", "optional"],
      ["Active", "Yes or No, to keep an old standard without it showing as current.", "optional"]
    ],
    buttons: [
      ["New", "Opens the New standard box."],
      ["Save", "Saves and closes the box."],
      ["Cancel", "Closes without saving."],
      ["Delete", "Shown when editing, to people who can manage the app. Asks you to confirm, then deletes."],
      ["Select", "Tick rows to export or delete several at once."]
    ],
    after: "Nothing changes in the accounts, in payroll or on the Roster. Orbit does not yet use these standards to build or check a roster: they are the rules you plan against by hand, next to the Sales forecast.",
    links: [
      { name: "Sales forecast", how: "The expected sales you apply these targets to.", to: "hr.forecast" },
      { name: "Stores", how: "Where the stores in the Store picker come from.", to: "estate.stores" },
      { name: "Roster", how: "Where you put people onto shifts once you know how many you need.", to: "hr.roster" }
    ],
    mistakes: [
      ["Daypart is required", "No daypart was chosen. Pick one."],
      ["A message asking you to fill in Min staff", "The Minimum staff box was emptied. Type a number, at least 1."],
      ["The store you want is not in the list", "Only active stores appear. Add or reactivate it in Kitchen, Estate, Stores."]
    ],
    tips: [
      "Start with one standard per daypart and no store; add store-specific ones only where a site is genuinely different."
    ]
  },

  "hr.forecast": {
    title: "Sales forecast",
    what: "What you expect to take on a given day, per store and daypart, with the number of transactions if you plan by covers or receipts. Once the day is over, type the actual sales and the list shows the <b>variance</b> as a percentage: green when within 10%, amber when further out. The same screen is in the Kitchen menu and the Employees menu.",
    when: [
      "Planning next week's staffing and prep for each store.",
      "After service, to record what was actually taken and see how good the forecast was."
    ],
    how: [
      "Open <b>Kitchen &rsaquo; Planning &rsaquo; Sales forecast</b> and click <span class='man-key'>New</span>. For this example, a cafe forecasts next Saturday's lunch.",
      "Set <b>Date</b> to next Saturday and choose the store in <b>Store</b>.",
      "Choose <i>Lunch</i> in <b>Daypart</b>.",
      "Type 1800 in <b>Forecast sales</b> and 150 in <b>Forecast transactions</b>. Leave <b>Actual sales</b> empty for now.",
      "Click <span class='man-key'>Save</span>. You should see <i>Saved</i> and the row with 1,800.00 under Forecast and nothing under Variance yet.",
      "On the Sunday, open the row, type 1950 in <b>Actual sales</b> and save.",
      "You should see a green <b>8.3%</b> badge under Variance: the actual was 8.3% above the forecast."
    ],
    fields: [
      ["Date", "The day the forecast is for. Starts as today.", "required"],
      ["Store", "Which store. Only active stores are listed.", "required"],
      ["Daypart", "Breakfast, Lunch, Afternoon, Evening or All day. Leave it on (none) for the whole day.", "optional"],
      ["Forecast sales", "The sales you expect.", "optional"],
      ["Forecast transactions", "The number of sales or covers you expect.", "optional"],
      ["Actual sales", "What was taken, typed in after the day. With it, the Variance column shows (actual minus forecast) divided by forecast.", "optional"],
      ["Note", "Anything that explains the figure, such as a local event or bad weather.", "optional"]
    ],
    buttons: [
      ["New", "Opens the New forecast box."],
      ["Save", "Saves and closes the box."],
      ["Cancel", "Closes without saving."],
      ["Delete", "Shown when editing, to people who can manage the app. Asks you to confirm, then deletes."],
      ["Select", "Tick rows to export or delete several at once."]
    ],
    after: "Nothing changes in the accounts. Actual sales are typed by hand here; they are not read from your tills. Orbit does not yet build the roster or a prep list from these figures, even though the note at the top of the empty list says so.",
    links: [
      { name: "Labour standards", how: "Divide the forecast by the sales-per-hour target to get the labour hours to plan.", to: "hr.labour" },
      { name: "Stores", how: "Where the stores in the Store picker come from.", to: "estate.stores" }
    ],
    mistakes: [
      ["Store is required", "No store was chosen, or you have no active stores yet. Add a store in Kitchen, Estate, Stores."],
      ["Date is required", "The Date box was cleared. Pick the day."],
      ["A record with Forecast date (date) and Daypart (daypart) already exists. Use a different one.", "There is already a forecast for that store, date and daypart. Open the existing row and change it instead."]
    ],
    tips: [
      "Keep filling in Actual sales: a few weeks of variances show whether your forecasts run high or low."
    ]
  },

  "hr.att": {
    title: "Attendance",
    what: "Who worked, on which day and from when to when, for everybody: staff, day workers and people an agency sends. There is <b>one record per person per day</b>, whether it came from the time clock, from a foreman who marked his crew, or from you. Pay is worked out from it, so a day corrected here is corrected on the payslip.",
    when: [
      "In the morning, to see who is in, who is late and who has not come.",
      "Before pay, to clear the days that do not say enough to pay from.",
      "Somebody questions their hours and you want to see the whole month.",
      "New people have started using the clock and Orbit does not know them."
    ],
    how: [
      "Open <b>Employees &rsaquo; Attendances &rsaquo; Attendance</b>. It opens on <b>Day</b>, today. The people who need a look are at the top. For this example, a workshop has a fitter marked <b>Not in</b>.",
      "Click the fitter. He is sick, so set <b>What kind of day</b> to <b>Paid leave</b> and click <span class='man-key'>Save</span>. The badge changes to <b>On leave</b>.",
      "At the end of the month click <b>To fix</b>. The number beside it is how many people have a day that cannot be paid from as it stands.",
      "Open a name. A day that says <i>Only one punch</i> needs the other time: type it and click <span class='man-key'>Save</span>. A day that says <i>No times</i> needs an answer: <span class='man-key'>Normal hours</span>, <span class='man-key'>Absent</span>, or <span class='man-key'>Other</span> for leave, a holiday or a night shift. The day leaves the list as soon as it is answered.",
      "When the list says every day is clear, pay can be reviewed.",
      "Click <b>Month</b> to see everybody on one sheet. Click any day to correct it.",
      "Click <b>New on the clock</b> to add the people the clock knows and Orbit does not. Tick them, choose what they are, choose the agency that sends them, and click <span class='man-key'>Add</span>. Their days come with them."
    ],
    fields: [
      ["Time in and Time out", "The first and last punch, or what was typed. A finish earlier than the start is read as after midnight.", "optional"],
      ["What kind of day", "Work, Night shift, Day and night, Holiday, Paid leave or Absent. A night shift is paid as a full day whatever the hours.", "required"],
      ["Project", "Where the day was worked, so its cost can go to that project. A foreman who marks a crew fills it in.", "optional"],
      ["Excuse coming late or leaving early", "Nothing is taken off for late arrival or early leaving on that day.", "optional"],
      ["Note", "Why the day was changed. Anyone reading the payslip later will thank you.", "optional"],
      ["Working hours", "On New on the clock: the shift these people follow. Without one, Orbit cannot tell who is late or missing.", "optional"]
    ],
    buttons: [
      ["Mark a crew", "Opens the screen a foreman uses on his phone."],
      ["Time clock", "The connection to the clock, and matching a name on the clock with a person in Orbit."],
      ["Normal hours", "Fills the day with the start and end of the person's shift."],
      ["Worked normal hours on every day below", "The same, for every day listed for that person. It asks first."],
      ["Absent on every empty day", "Marks every day with no times as absent. Days with one punch are left for you."],
      ["Use the clock's times", "Shown on a day that was corrected by hand. It puts back what the clock said."],
      ["Add", "Creates the ticked people in this company and brings in their days."]
    ],
    after: "Nothing is posted to the accounts. Drafts of the month's pay follow the corrected days. A day that is inside a payslip already posted can no longer be changed. A day you corrected is never overwritten by the clock.",
    links: [
      { name: "Mark a crew", how: "What a foreman marks on site lands here.", to: "hr.crew" },
      { name: "Time clock", how: "Punches arrive from it every half hour.", to: "hr.clock" },
      { name: "Payslip Runs", how: "Pay is worked out from these days.", to: "hr.runs" },
      { name: "Requests", how: "Approved paid leave fills the day by itself.", to: "hr.leaves" }
    ],
    mistakes: [
      ["Give the times, or choose what kind of day it was.", "You saved a working day with no times. Type them, or choose Absent, Paid leave or Holiday."],
      ["Give both the time in and the time out.", "On To fix, a day needs both times to be paid from."],
      ["This person has no working hours set, so there are no normal hours to fill.", "Give the person a shift on their contract, or type the times."],
      ["Choose the agency that supplies them.", "Agency workers are paid through an agency, so Orbit needs to know which. Choose it, or New agency."],
      ["Someone is missing from the lists", "Only people with working hours, or with at least one day recorded, are shown. Give them a shift on their contract."]
    ],
    tips: [
      "Look at To fix once a week instead of once a month. People still remember what happened on Tuesday.",
      "Someone paid by the day is not listed for a few blank days, because a day not worked is not paid. They are listed when most of the month is blank."
    ]
  },

  "hr.crew": {
    title: "Mark a crew",
    what: "For a foreman, on a phone, on a site with no time clock. He chooses the site, taps <b>Here</b> or <b>Absent</b> beside each worker, and saves. He sees names and hours only: no pay, no contracts, no personal details.",
    when: [
      "Every morning or at the end of the day, on a site without a clock.",
      "The clock on site was off and the day is missing."
    ],
    how: [
      "Open <b>Contracting &rsaquo; Mark a crew</b>, or <b>Employees &rsaquo; Attendances &rsaquo; Mark a crew</b>.",
      "Choose the <b>Site</b>. Orbit remembers it for tomorrow. The workers who were on this site in the last two weeks are listed first.",
      "Check the hours in <b>From</b> and <b>To</b>. They start as the normal working hours.",
      "Tap <span class='man-key'>Everyone is here</span>, then tap <span class='man-key'>Absent</span> for whoever is not. For this example, eleven of twelve labourers came.",
      "Tap <span class='man-key'>Save</span>. You should see <i>Saved for</i> and the day."
    ],
    fields: [
      ["Site", "The project the crew worked on. Their cost goes to it.", "required"],
      ["Day", "Today, or up to a week back. An older day is corrected by whoever prepares pay.", "required"],
      ["From and To", "The hours of everybody marked Here in this save. For people with other hours, save them separately.", "required"]
    ],
    buttons: [
      ["Here", "This worker came. Tap again to take the mark off."],
      ["Absent", "This worker did not come."],
      ["Everyone is here", "Marks everybody not marked yet."],
      ["Show all workers", "Adds workers who were not on this site lately, such as somebody sent from another site."],
      ["Save", "Records the marks for that day."]
    ],
    after: "The days appear at once in Attendance, with the site on them. Pay and the agency's hours are worked out from them. Nothing is posted to the accounts.",
    links: [
      { name: "Attendance", how: "The same days, for whoever prepares pay.", to: "hr.att" }
    ],
    mistakes: [
      ["Choose the project first.", "The Site box is empty."],
      ["Give the hours they worked, from and to.", "Somebody is marked Here and one of the two times is empty."],
      ["Your role cannot mark a crew.", "It needs Work in Employees, Contracting or Projects. Ask an administrator."],
      ["A crew can be marked up to a week back.", "The day is too old for this screen. Ask whoever prepares pay to correct it in Attendance."]
    ],
    tips: [
      "Two crews with different hours: mark and save the first, change From and To, then mark and save the second.",
      "Somebody who punched the clock and is marked here keeps the clock's times on record."
    ]
  },

  "hr.roster": {
    title: "Roster",
    what: "Every shift, one row each: who works it, the date, the hours, the role, the store and whether it has been published to the team. The last column, <b>Watch out</b>, is why this screen exists: each shift is checked against what that person said they can work, the leave already approved and the rest of their day, and anything that disagrees is reported. It is a warning and never a refusal.",
    when: [
      "Going through next week's shifts before publishing them.",
      "A shift was given out and nobody turned up, and you want to know whether it was ever possible.",
      "Somebody needs to hand a shift over.",
      "You want a shift with real hours and a store on it, rather than a name in a grid cell."
    ],
    how: [
      "Open <b>Employees &rsaquo; Attendances &rsaquo; Roster</b>. Every shift is listed, newest first.",
      "Click <span class='man-key'>Filters</span> &rsaquo; <b>Something is wrong with it</b>. What is left is the list to deal with before the rota goes out.",
      "Open one. For this example, a barista is on Friday 08:00 to 13:00 and told you in September that she cannot work Friday mornings.",
      "The shift opens with a framed note: <i>Worth checking before you publish this: Said they are not available on a Friday (06:00 to 12:00): School run.</i> Underneath it reads <i>None of this stops you: you may know something the form does not.</i>",
      "Either change the <b>From</b> and <b>To</b> hours, or change the <b>Employee</b>, and click <span class='man-key'>Save</span>. Open it again and the note is gone.",
      "To publish, set <b>Published</b> to <i>Published to the team</i> and save. Until then the shift is a draft nobody has been told about.",
      "If the person cannot work it and you have nobody to swap in yet, click <span class='man-key'>Hand it over</span>: choose give-away or swap, type the reason, and it waits in <b>Shift swaps</b> for a decision.",
      "For filling in a whole week quickly, use <b>Week planner</b>: a grid with a cell per person per day, and a red <b>!</b> on any cell with the same problem."
    ],
    fields: [
      ["Employee", "Who works it.", "required"],
      ["Date", "The day.", "required"],
      ["From / To", "The hours. Leave both empty for a shift with no set hours; with hours, they are what availability is checked against.", "optional"],
      ["Role", "What they are doing, for example Barista or Floor.", "optional"],
      ["Store", "Which branch, where you have more than one.", "optional"],
      ["Break (minutes)", "Unpaid break inside the shift.", "optional"],
      ["Published", "Until it is published the rota is a draft nobody has been told about.", "optional"],
      ["Note", "Anything worth saying. A hand-over writes who the shift came from here.", "optional"],
      ["Watch out", "Not a field. What the database found wrong with this shift, in words.", "auto"]
    ],
    buttons: [
      ["New", "Opens the old range assigner: one person, one shift, over a run of days."],
      ["Hand it over", "Asks for the shift to be given away or swapped. Nothing changes until it is approved."],
      ["Delete", "Takes the shift off the rota."],
      ["Filters", "<b>Something is wrong with it</b>, <b>Worth a look</b>, <b>From today on</b> and <b>Not published yet</b>."],
      ["Group By", "<b>Employee</b>, <b>Date</b> or <b>Store</b>."]
    ],
    after: "<p>Nothing posts to the accounts, and the rota is not read by payroll: payslips use attendance and the contract.</p><p>What a shift is checked against: a rule on <b>Availability</b> saying the person cannot work those hours (reported as a problem), a rule saying when they <i>are</i> free with the shift falling outside it (a softer note), leave that somebody has already approved, and another shift of theirs the same day over the same hours. A split shift is fine: lunch and then dinner is the ordinary shape of a restaurant day, and only an overlap is reported.</p><p>None of it blocks a save. The person building a rota knows things the form does not, and a system that refuses on a rule it half understands gets worked around rather than used.</p>",
    links: [
      { name: "Week planner", how: "The same rota as a grid, for filling in a week quickly.", to: "hr.rosterweek" },
      { name: "Availability", how: "What people said they can and cannot work, which is what Watch out reads.", to: "hr.avail" },
      { name: "Shift swaps", how: "Where a hand-over waits, and where approving it moves the shift.", to: "hr.swaps" },
      { name: "Shifts", how: "The named patterns the week planner puts into a cell.", to: "hr.shifts" },
      { name: "Attendance", how: "What people actually worked, which is what payroll pays.", to: "hr.att" },
      { name: "Requests", how: "Approved leave here is one of the things a shift is checked against.", to: "hr.leaves" }
    ],
    mistakes: [
      ["Something is wrong with it, but I know they can work it", "Publish it anyway. The warning is information; if their availability has changed, change it on the Availability screen so the rota stops asking."],
      ["Watch out says On annual leave", "Somebody approved that leave. Either the leave or the shift is wrong; the leave is usually the one with a paper trail."],
      ["Watch out says Also rostered the same day", "Two shifts of theirs run over the same hours. A split shift with a gap is fine; this is an actual clash."],
      ["Could not save: (reason)", "The database refused it, for example because your role cannot write in the Employees app."],
      ["Hand it over is not there", "A request is already waiting on this shift. Decide it in Shift swaps first."]
    ],
    tips: [
      "Work the list down with <b>Something is wrong with it</b> on, then publish. It takes a minute and it is the whole difference between a rota that holds and one that does not.",
      "Put the hours on a shift. Without them, availability can only be checked by the day, which is far less use.",
      "Group by <b>Employee</b> to read somebody's month, or by <b>Store</b> to see a branch's week."
    ]
  },

  "hr.rosterweek": {
    title: "Week planner",
    what: "The same rota as a grid: one row per active employee, one column per day from Monday to Sunday, and a shift name or <i>Off</i> in each cell. A change saves the moment you make it. A cell carrying a red <b>!</b> clashes with something, and hovering it says what.",
    when: [
      "Filling in a whole week from nothing, which is much faster here than one shift at a time.",
      "Looking at the shape of a week: who is on too much, who is on nothing.",
      "Moving a week forward or back to plan ahead."
    ],
    how: [
      "Make sure your shifts exist on <b>Employees &rsaquo; Attendances &rsaquo; Shifts</b>. For this example, a hotel reception rotas Morning and Evening.",
      "Open <b>Employees &rsaquo; Attendances &rsaquo; Week planner</b>. You should see <i>Week of</i> and this week's Monday, and a grid of your active employees.",
      "Click <span class='man-key'>Next</span> to move to next week.",
      "In the first receptionist's row, choose <i>Morning</i> under Mon, Tue and Wed. After each choice you should see <i>Roster updated</i>.",
      "Choose <i>Evening</i> under Thu and Fri and leave Sat and Sun on <i>Off</i>.",
      "If a cell shows a red <b>!</b>, hover it: <i>Said they are not available on a Friday (06:00 to 12:00): School run</i>, or <i>On annual from 15 to 17 October</i>. Pick somebody else, or go to <b>Roster</b> and open the shift to see it in full.",
      "Click <span class='man-key'>This week</span> to come back."
    ],
    fields: [
      ["Day cell", "The named shift that person works that day, or Off. Choosing a shift saves it; choosing Off takes that day off the rota.", "optional"]
    ],
    buttons: [
      ["Prev", "The week before."],
      ["This week", "Back to the current week."],
      ["Next", "The week after."]
    ],
    after: "<p>Nothing posts. A cell writes one shift on the rota with the pattern's name; the hours, the store, the role and publishing live on the shift itself, over on <b>Roster</b>.</p><p>A person can now have more than one shift in a day, because a split shift is normal. This grid shows one cell per day, so where there are two it shows the first; open <b>Roster</b> to see both.</p>",
    links: [
      { name: "Roster", how: "The same shifts in full: hours, store, role, publishing, and the reason behind any warning.", to: "hr.roster" },
      { name: "Shifts", how: "The named patterns offered in each cell.", to: "hr.shifts" },
      { name: "Availability", how: "What puts the red mark on a cell.", to: "hr.avail" }
    ],
    mistakes: [
      ["Add employees first.", "There are no active employees."],
      ["Create a shift first (Attendances > Shifts).", "There are no active shifts to choose. Create one on the Shifts screen."],
      ["Could not save: (reason)", "The change was refused, for example because your role cannot edit the Employees app. Reload the week to see what is really saved."],
      ["A shift is missing from the cells", "It was archived on the Shifts screen. Only active shifts are offered."],
      ["A cell shows Off but Roster shows a shift that day", "The shift has no pattern on it, only hours. The grid can only show a pattern; the Roster list shows everything."]
    ],
    tips: [
      "Fill the week here, then go to <b>Roster</b> with <b>Something is wrong with it</b> on and fix what it found.",
      "The grid shows only active employees, so archive leavers to keep it short.",
      "No print button: use your browser's own Print if you need it on paper."
    ]
  },

  "hr.clock": {
    title: "Time clock",
    what: "Connects your online time clock to Orbit, so nobody exports and imports a file. Every half hour Orbit reads the new punches. A person's first punch of the day becomes their time in and the last becomes their time out, and the draft payslips of people paid from a time sheet follow. It works with HikCentral Connect, also called Hik-Connect for Teams.",
    when: [
      "Staff punch on a clock that reports to HikCentral Connect, and you prepare pay in Orbit.",
      "A new person punches under a name Orbit does not know yet.",
      "The screen says <b>Needs attention</b>, or the times on the payslips look old."
    ],
    how: [
      "Ask the administrator of your HikCentral Connect account to create an app key and a secret key for its OpenAPI. For this example, a bakery with one shop connects its clock.",
      "Open <b>Employees &rsaquo; Attendances &rsaquo; Time clock</b> and click <span class='man-key'>Connect a time clock</span>.",
      "In <b>Address</b>, paste the address you see when signed in to HikCentral Connect, up to .com. Then paste the <b>App key</b> and the <b>Secret key</b>.",
      "Under <b>People of</b>, tick every company whose people punch on this clock.",
      "Click <span class='man-key'>Save and check</span>. After a few seconds you should see <b>Connected</b> and the number of new punches. The first check reads this month from its first day.",
      "If a table lists names that are not matched, choose the employee next to each one. You should see <i>Matched. 14 days filled in</i>. Orbit remembers the name.",
      "Open the draft run in <b>Payroll &rsaquo; Payslip Runs</b>. The payslips are worked out from the new times, and again each time you open it after new punches."
    ],
    fields: [
      ["Name", "What you call this clock. Time clock to start with.", "optional"],
      ["Address", "The HikCentral Connect address of your account. It must end in hikcentralconnect.com or hik-connect.com.", "required"],
      ["App key", "The key that names your account to the clock service.", "required"],
      ["Secret key", "The password that goes with the app key. It is stored in Orbit's database and never shown again. Leave it empty when editing to keep it; it is asked again if the address or the app key changes.", "required"],
      ["Time zone", "Used when the clock sends a time without saying where it was. It starts as your computer's.", "required"],
      ["People of", "The companies whose employees punch on this clock. The company you are in is always included.", "required"],
      ["Check every half hour", "Untick to pause. The days already filled in stay.", "optional"]
    ],
    buttons: [
      ["Connect a time clock", "Opens the box for a new connection."],
      ["Check now", "Reads the new punches without waiting for the next half hour."],
      ["Edit", "Changes the connection."],
      ["Save and check", "Saves, then reads the punches."],
      ["Disconnect", "Removes the connection, its keys and the punches kept with it, after you confirm. The days already filled in stay."],
      ["Employee (in the table)", "Says who a name on the clock is. Their days of this month and last month fill in at once."]
    ],
    after: "Nothing posts to the accounts. The times go to the days on each payslip. A day corrected by hand keeps its times. A person who punches on a day marked as a holiday is shown as working that day. Each check also looks two days back, because a clock that was offline sends its punches late. Two punches less than 10 minutes apart count as one. A punch before 04:00 closes the evening before when the person punched in the 14 hours before it, so someone who starts at 19:00 and leaves at 02:00 has one day. Someone who leaves later in the morning looks like a new day: their days are marked <b>Pending review</b> when only one punch is left on them, and you choose <i>Night shift</i> on the payslip. Today is not judged until it is over, so nobody is absent or leaving early in the middle of the day. Only people who can change employees and see salaries, in every company the clock covers, can open this screen.",
    links: [
      { name: "Payslip Runs", how: "Draft runs follow the clock when you open them. Import clock file still works for a clock that is not online.", to: "hr.runs" },
      { name: "Shifts", how: "The hours each day is compared with.", to: "hr.shifts" },
      { name: "Employees", how: "A name on the clock that is the same as the employee's name is matched by itself.", to: "hr.emp" }
    ],
    mistakes: [
      ["The clock service refused: (reason)", "The app key or the secret key is wrong, or your HikCentral Connect plan does not include the OpenAPI. Ask the account's administrator."],
      ["The clock service did not answer. Check the address.", "The address is wrong or the service is down. Copy the address again from your browser."],
      ["The address must look like https://xxx.hikcentralconnect.com", "Another address was typed. Use the one you see when signed in to HikCentral Connect."],
      ["The clock sent (number) records but Orbit could not read a name and a time in them.", "The clock answers in a form Orbit does not know. Ask for help: Orbit has kept the form of the answer, without anybody's data."],
      ["Your role cannot manage the time clock in every company you chose.", "You need to change employees and see salaries in each ticked company. Untick the others, or ask an administrator."]
    ],
    tips: [
      "Match the names the first time and the rest of the year needs no work.",
      "A person who uses two clocks under two names can be matched twice: the day is the first in and the last out of both."
    ]
  },

  "hr.shifts": {
    title: "Shifts",
    what: "The named working patterns you put people on in the Roster grid, such as <i>Morning</i>, <i>Evening</i> or <i>Night</i>, each with its start, end, work days, grace and paid hours. People paid from a time sheet have their days compared with their shift.",
    when: [
      "Before using the Roster for the first time.",
      "Your opening hours change and a pattern needs new times.",
      "A pattern is no longer used: archive it so it stops appearing on the Roster."
    ],
    how: [
      "Open <b>Employees &rsaquo; Attendances &rsaquo; Shifts</b> and click <span class='man-key'>New</span>. For this example, a pharmacy sets up its late shift.",
      "Type <i>Late</i> in <b>Name</b>.",
      "Set <b>Start time</b> to 13:00 and <b>End time</b> to 21:00.",
      "Type 30 in <b>Break (minutes)</b> and 7.5 in <b>Paid hours</b>.",
      "Click <span class='man-key'>Save</span>. You should see <i>Saved</i> and a row showing Late, 13:00, 21:00, 30 and 7.5.",
      "Open the Roster. <i>Late</i> is now one of the choices in every day cell."
    ],
    fields: [
      ["Name", "The shift name shown in the Roster cells, for example Day shift or Night shift.", "required"],
      ["Start time", "When the shift starts. A new shift starts at 08:00.", "optional"],
      ["End time", "When it ends. A new shift starts at 17:00.", "optional"],
      ["Work days", "The days the shift is worked. Monday to Friday on a new shift. For someone paid by the month from a time sheet, a work day with no times is an absence, and time worked on any other day is all overtime.", "optional"],
      ["Saturday end", "Only when Saturday finishes at a different time. Blank uses End time.", "optional"],
      ["Grace (minutes)", "How late someone may arrive before it counts. Past the grace the whole delay counts, from the start time.", "optional"],
      ["Break (minutes)", "The unpaid break within the shift. A new shift starts at 60.", "optional"],
      ["Paid hours", "The paid working hours in the shift. Type it yourself: it is not worked out from the times and the break.", "optional"]
    ],
    buttons: [
      ["New", "Opens the New shift box."],
      ["Save", "Saves and closes the box."],
      ["Cancel", "Closes without saving."],
      ["Select", "Tick rows to Archive them (hidden from the Roster, history kept) or Delete them."]
    ],
    after: "Nothing posts to the accounts. Active shifts are the choices in the Roster grid. Deleting a shift leaves roster days that used it without a shift. Payroll reads the shift of a contract that is paid from a time sheet: start, end, Saturday end, grace and work days. Changing a shift changes the draft payslips the next time they are worked out, never a posted one. For contracts paid from a salary structure, overtime comes from attendance and the contract's daily hours.",
    links: [
      { name: "Roster", how: "Where shifts are put onto people and days.", to: "hr.roster" },
      { name: "Contracts", how: "Daily Hours on the contract is what payroll uses for expected hours.", to: "hr.contracts" }
    ],
    mistakes: [
      ["Tick at least one work day", "Every work day is unticked. Tick the days this shift is worked."],
      ["Name required", "The Name box is empty. Type a name."],
      ["A shift cannot be removed from the box", "The shift box has no Delete button. Use Select on the list, tick it, then Archive or Delete."]
    ],
    tips: [
      "Archive a pattern you have stopped using instead of deleting it, so old roster weeks still show what people worked."
    ]
  },

  "hr.leaves": {
    title: "Time Off Requests",
    what: "A <b>time off request</b> records days an employee is away: <b>Paid time off</b>, <b>Sick leave</b> or <b>Unpaid</b>. A saved request waits as <b>To approve</b> until someone clicks <span class='man-key'>Approve</span>. For paid and sick leave, the box shows the employee's balance for the year: days allocated on Allocations, minus approved days already taken. Approval is refused when it would take the balance below zero.",
    when: [
      "An employee asks for holiday, or phones in sick.",
      "You approve a request waiting in the list.",
      "You want to check how many days someone has left this year."
    ],
    how: [
      "Make sure the employee has an allocation for the year on <b>Employees &rsaquo; Time Off &rsaquo; Allocations</b>. For this example, a clinic's dental nurse has 21 paid days for 2026 and asks for a week off.",
      "Open <b>Employees &rsaquo; Time Off &rsaquo; Requests</b> and click <span class='man-key'>New</span>.",
      "Choose the nurse in <b>Employee</b> and leave <b>Type</b> on <i>Paid time off</i>.",
      "Set <b>From</b> to Monday 10 August and <b>To</b> to Friday 14 August.",
      "Type 5 in <b>Days</b>. Orbit does not count the days from the dates, so type the working days yourself.",
      "Read the line under Days. You should see <i>Balance 2026: allocated 21, taken 0, remaining 21 day(s).</i>",
      "Click <span class='man-key'>Save</span>. You should see <i>Saved</i> and the request in the list with a <b>To approve</b> badge.",
      "When the manager agrees, open the request and click <span class='man-key'>Approve</span>. You should see <i>Approved</i> and a green <b>Approved</b> badge.",
      "Open a new request for the same nurse. The balance line now says <i>taken 5, remaining 16</i>."
    ],
    fields: [
      ["Employee", "Who is taking time off. Only active employees are listed.", "required"],
      ["Type", "Paid time off, Sick leave or Unpaid. Paid and sick leave are checked against that type's allocation; unpaid leave has no limit.", "optional"],
      ["From", "The first day off. It also decides which year's balance is used, and which pay period counts the leave. Starts as today.", "optional"],
      ["To", "The last day off. Starts as today.", "optional"],
      ["Days", "How many days are requested, in half days if needed. Not worked out from the dates. It is what the balance and any approval rule count. Starts at 1.", "optional"],
      ["Balance line", "Allocated, taken and remaining days for the employee, type and year. It turns red when remaining is below zero, and says when no allocation is set.", "auto"]
    ],
    buttons: [
      ["New", "Opens the New time off box."],
      ["Save", "Saves the request. A new request is saved as To approve."],
      ["Cancel", "Closes without saving."],
      ["Approve", "Shown on a saved request not yet approved. Checks the balance for paid and sick leave, then checks approval rules for leave requests. If none applies, the request becomes Approved."],
      ["Delete", "Shown on a request still waiting for approval, to people who can edit the Employees app. Deletes it after you confirm. An approved or refused request cannot be deleted."],
      ["Filters", "To approve, or Approved."],
      ["Group By", "Group by Employee or by Type."]
    ],
    after: "An approved request counts as taken in the employee's balance for the year of its From date. When a payslip run is generated, approved days whose From date falls inside the pay period appear as <b>Leave Days</b> on the payslip. Leave days do not change pay on their own, and unpaid leave is not deducted automatically: only a salary head whose formula uses <i>leave_days</i> changes the amount. If an approval rule for leave requests covers this many days, Approve sends the request to the named approver instead; it appears in Settings, Approvals and on My Desk. Creating and changing requests is written to the Activity log.",
    links: [
      { name: "Allocations", how: "Grant the yearly days that approval checks against.", to: "hr.alloc" },
      { name: "Approval Rules", how: "A rule for leave requests counts days, not money: set it at 5 to send a week or more to a named approver.", to: "approvals.rules" },
      { name: "Approvals", how: "Where the approver signs off a request sent to them.", to: "approvals.inbox" },
      { name: "Payslips", how: "Approved days in the period show as Leave Days.", to: "hr.slips" },
      { name: "Employees", how: "The Time Off counter on an employee opens this list.", to: "hr.emp" }
    ],
    mistakes: [
      ["Add an employee first", "There are no active employees. Add one in Employees."],
      ["Exceeds balance: only (number) day(s) remaining. Add an allocation first.", "Approving would take the balance below zero. Check the Days typed, give the employee more days on Allocations, or record the extra days as Unpaid."],
      ["(No allocation set - add one under Time Off > Allocations.)", "Shown in the balance line when the employee has no allocation of this type for that year. Approval of paid or sick leave will be refused until you add one."],
      ["Sent for approval ((currency) (days))", "Not an error: an approval rule covers this many days. The amount is shown with the currency sign, but it is the number of days. Once the approver approves it, open the request and click Approve again."],
      ["Already awaiting approval", "The request was already sent to the approver and they have not decided yet."],
      ["Could not approve: (reason)", "The database refused the change, for example because your role cannot edit the Employees app."]
    ],
    tips: [
      "There is no Refuse button. Delete a request that was turned down or entered by mistake while it is still waiting; unapproved requests never count against the balance or on payslips.",
      "An approved request can still be edited and saved without the balance being checked again, so re-check the balance line if you change Days after approving."
    ]
  },

  "hr.alloc": {
    title: "Allocations",
    what: "An <b>allocation</b> grants an employee a number of days of one leave type for one calendar year, for example 21 days of paid time off for 2026. Time Off Requests checks paid and sick leave against these days before approving. Several allocations for the same employee, type and year add up.",
    when: [
      "At the start of each year, to give everyone their entitlement.",
      "A new starter joins part way through the year.",
      "Someone is granted extra days, for example for long service or carried-over leave."
    ],
    how: [
      "Open <b>Employees &rsaquo; Time Off &rsaquo; Allocations</b> and click <span class='man-key'>New</span>. For this example, a shop gives its store supervisor 21 days of holiday for 2026.",
      "Choose the supervisor in <b>Employee</b>.",
      "Leave <b>Type</b> on <i>Paid time off</i> and <b>Year</b> on 2026.",
      "Type 21 in <b>Days allocated</b>.",
      "Click <span class='man-key'>Save</span>. You should see <i>Saved</i> and a row with the supervisor, Paid time off, 2026 and 21.",
      "Add a second allocation of 6 days of <i>Sick leave</i> for 2026 the same way.",
      "On <b>Time Off Requests</b>, start a paid request for the supervisor. The balance line should show <i>allocated 21</i>."
    ],
    fields: [
      ["Employee", "Who is granted the days. Only active employees are listed.", "required"],
      ["Type", "Paid time off, Sick leave or Unpaid. Unpaid leave is never checked against a balance, so an unpaid allocation has no effect.", "optional"],
      ["Year", "The calendar year the days are for. A request counts against the year of its From date. Starts as this year.", "optional"],
      ["Days allocated", "How many days are granted, in half days if needed.", "optional"]
    ],
    buttons: [
      ["New", "Opens the New allocation box."],
      ["Delete", "On a saved allocation, to people with Manage rights on the Employees app. Deletes it after you confirm; the confirmation warns when leave is already taken that year, because the balance can then go below zero."],
      ["Save", "Saves and closes the box."],
      ["Cancel", "Closes without saving."],
      ["Group By", "Group by Employee."],
      ["Export", "Downloads the list as a CSV file."]
    ],
    after: "Nothing posts to the accounts. The days add to the employee's balance for that type and year, which Time Off Requests shows and checks when a request is approved. Unused days are not carried into the next year automatically: add them to next year's allocation yourself.",
    links: [
      { name: "Time Off Requests", how: "Requests are approved against these balances.", to: "hr.leaves" },
      { name: "Employees", how: "Allocations are per employee.", to: "hr.emp" }
    ],
    mistakes: [
      ["Add an employee first", "There are no active employees. Add one in Employees."],
      ["A balance is higher than expected", "The employee has more than one allocation for that type and year, and they add up. Open the extra one and set its days to 0."],
      ["Could not save: (reason)", "The database refused the change, for example because your role cannot edit the Employees app."]
    ],
    tips: [
      "To cancel an allocation, open it and click Delete, or set Days allocated to 0 to keep a record of it.",
      "Check the Year before saving: an allocation for the wrong year leaves this year's balance at zero."
    ]
  },

  "hr.struct": {
    title: "Salary Structures",
    what: "A <b>salary structure</b> is a named set of salary heads, the recipe that turns a contract into a payslip. The structure only holds a name; its heads (basic pay, allowances, overtime, deductions, totals) are added on Salary Heads and linked to it. Each contract chooses one structure. A company may already have a <i>Standard Staff</i> structure with example heads.",
    when: [
      "Setting up payroll, before contracts are made running.",
      "One group of staff is paid differently, for example hourly kitchen crew and salaried managers.",
      "A structure is no longer used: archive it."
    ],
    how: [
      "Open <b>Employees &rsaquo; Payroll &rsaquo; Salary Structures</b> and click <span class='man-key'>New</span>. For this example, a contractor sets up pay for its site crew.",
      "Type <i>Site crew</i> in <b>Name</b> and click <span class='man-key'>Save</span>. You should see <i>Saved</i> and the structure with a green <b>Active</b> badge.",
      "Open <b>Salary Heads</b> and add the heads for it, choosing <i>Site crew</i> in each head's <b>Structure</b>: for example BASIC, OT, SSF and NET.",
      "Open each site worker's contract, choose <i>Site crew</i> in <b>Salary Structure</b>, and save.",
      "Open a draft payslip for one of them and click <span class='man-key'>Compute</span>. You should see one line for each active head of <i>Site crew</i>."
    ],
    fields: [
      ["Name", "What the structure is called, for example Site Labour, Staff or Management.", "required"],
      ["Status", "In the list only: Active, or Archived after using Select, Archive.", "auto"]
    ],
    buttons: [
      ["New", "Opens the New salary structure box."],
      ["Save", "Saves the name and closes the box."],
      ["Cancel", "Closes without saving."],
      ["Select", "Tick rows to Archive or Delete them."],
      ["Export", "Downloads the list as a CSV file."]
    ],
    after: "Nothing posts to the accounts. Payslips are computed from the active heads linked to the contract's structure. <b>Deleting a structure also deletes all its salary heads</b>, and every contract that used it is left with no structure, so a payslip run then skips those contracts. Archiving only marks the structure; the contract pickers still list it.",
    links: [
      { name: "Salary Heads", how: "Where the lines of the structure are defined.", to: "hr.heads" },
      { name: "Contracts", how: "Each contract picks the structure that builds its payslip.", to: "hr.contracts" },
      { name: "Payslip Runs", how: "Generate payslips skips any running contract without a structure.", to: "hr.runs" }
    ],
    mistakes: [
      ["Name required", "The Name box is empty. Type a name."],
      ["The contract's salary structure has no heads.", "Shown on a payslip when the structure has no heads. Add heads on Salary Heads with this structure chosen."],
      ["Nothing to pay: (number) running contract(s) have no wage/structure or have ended.", "Shown on a payslip run when running contracts have no structure, for example after their structure was deleted. Choose a structure on each contract."]
    ],
    tips: [
      "Most businesses need one or two structures. Build the new one fully and test it on a single payslip before moving contracts onto it."
    ]
  },

  "hr.heads": {
    title: "Salary Heads",
    what: "A <b>salary head</b> is one line of a payslip: basic pay, a housing allowance, overtime, social security, tax, or the gross and net totals. Each head belongs to one salary structure, has a category (earning, deduction, benefit, employer cost or total), and a computation type that says how its amount is worked out. When a payslip is computed, Orbit works through the structure's active heads in <b>Sequence</b> order, lowest first.",
    when: [
      "Setting up payroll, to define what a payslip contains.",
      "An allowance, a deduction or a tax rate changes.",
      "You need to check why a payslip came out at a particular figure."
    ],
    how: [
      "Open <b>Employees &rsaquo; Payroll &rsaquo; Salary Heads</b> and click <span class='man-key'>New</span>. For this example, a restaurant pays a line cook a 2,600 monthly wage (26 working days, 8 hours a day, so a day rate of 100 and an hourly rate of 12.50).",
      "Add BASIC: <b>Code</b> BASIC, <b>Name</b> Basic salary, your <b>Structure</b>, <b>Category</b> Earning, <b>Computation type</b> Per worked day, <b>Sequence</b> 10. Save. For a basic head this pays day rate x worked days.",
      "Add HRA named Housing allowance: Earning, <i>% of a base head</i>, <b>Amount</b> 25, <b>Base head</b> BASIC, Sequence 20.",
      "Add TRANSPORT named Transport allowance: Earning, <i>Fixed amount</i>, Amount 150, Sequence 30.",
      "Add OT named Overtime: Earning, <i>Overtime (hours x rate)</i>, Amount 0 so the contract's 1.25 multiplier is used, Sequence 40.",
      "Add GROSS named Gross salary: Category <i>Total</i>, Sequence 60. Add SSF named Social security: Deduction, <i>% of a base head</i>, 3, base BASIC, Sequence 70. Add TAX named Income tax: Deduction, <i>Formula</i>, <b>Formula</b> <i>GROSS * 0.05</i>, Sequence 80. Add NET named Net pay: Category <i>Total</i>, Sequence 90.",
      "Say the cook checked in on 24 days for 200 hours. Expected hours are 24 x 8 = 192, so overtime is 8 hours.",
      "Open a draft payslip for the cook and click <span class='man-key'>Compute</span>. You should see Basic salary 2,400.00, Housing allowance 600.00, Transport allowance 150.00, Overtime 125.00 (8 x 12.50 x 1.25), Gross 3,275.00, Social security 72.00, Income tax 163.75, Total deductions 235.75 and Net pay 3,039.25."
    ],
    fields: [
      ["Code", "A short unique code, for example BASIC, HRA or OT. Saved in capitals. Once computed, a head's amount can be used by its code in later percentage and formula heads.", "required"],
      ["Name", "The label shown on the payslip.", "required"],
      ["Structure", "Which salary structure the head belongs to.", "required"],
      ["Category", "Earning and Benefit add to gross pay. Deduction is taken off to reach net pay. Employer cost (EOS / employer SSF) is not in gross or net: it shows separately as cost to the company and is posted as a provision. Total shows a running total: net pay if the code contains NET, otherwise gross.", "optional"],
      ["Computation type", "<b>Fixed amount</b>: the Amount. <b>% of a base head</b>: Amount per cent of the base head. <b>Per worked day</b>: for the code BASIC, day rate x worked days; for any other code, Amount x worked days. <b>Per worked hour</b>: Amount x worked hours. <b>Overtime</b>: overtime hours x hourly rate x Amount, or x the contract's multiplier when Amount is 0. <b>Undertime</b>: undertime hours x hourly rate (Amount is ignored). <b>Formula</b>: the Formula. A Total head ignores this setting.", "optional"],
      ["Amount / rate / multiplier", "The fixed amount, the percentage (25 means 25%), the per-day or per-hour rate, or the overtime multiplier, depending on the type.", "optional"],
      ["Base head (for %)", "The code a percentage applies to, such as BASIC or GROSS. Starts as BASIC. BASIC means the prorated basic head once it has been computed, or the full monthly wage before that.", "optional"],
      ["Formula (for Formula type)", "An expression using head codes already computed and these values: BASIC, GROSS, NET, wage, working_days, daily_hours, day_rate, hour_rate, worked_days, worked_hours, ot_hours, ut_hours, leave_days. Maths functions such as min, max and round work. For example <i>GROSS * 0.05</i>. A formula with a mistake in it gives 0 without warning.", "optional"],
      ["Sequence", "The order of computation, lowest first. Put earnings before totals and deductions, and any head before the heads that use its code. Starts at 10.", "optional"],
      ["Active", "Yes or No. Inactive heads are skipped when a payslip is computed.", "optional"]
    ],
    buttons: [
      ["New", "Opens the New salary head box."],
      ["Save", "Saves and closes the box."],
      ["Cancel", "Closes without saving."],
      ["Filters", "Earnings (earning and benefit heads) or Deductions."],
      ["Group By", "Group by Structure or by Category."],
      ["Select", "Tick rows to Archive (make inactive) or Delete them."]
    ],
    after: "Nothing posts when you save a head. Heads are used when a payslip is computed, on a payslip or through Generate payslips on a run, and every amount is rounded to two decimals. Payslips already computed keep their lines: changing a head only affects payslips computed afterwards, so regenerate draft payslips after a change. When a payslip is posted, gross pay is debited to a salary expense account, net pay is credited to the Salaries payable account and deductions to the Payroll deductions account, both chosen in Settings, Companies; employer costs are debited to the same expense account and credited to the deductions account as a provision.",
    links: [
      { name: "Salary Structures", how: "Each head belongs to one structure.", to: "hr.struct" },
      { name: "Contracts", how: "Wage, working days, daily hours and the overtime multiplier come from the contract.", to: "hr.contracts" },
      { name: "Attendance", how: "Worked days, worked hours, overtime and undertime come from attendance.", to: "hr.att" },
      { name: "Payslips", how: "Compute on a payslip shows exactly what each head produced.", to: "hr.slips" }
    ],
    mistakes: [
      ["Code and name required", "Code or Name is empty. Fill in both."],
      ["Pick a structure", "No structure is chosen, usually because none exists yet. Create one on Salary Structures first."],
      ["A formula or percentage head comes out as 0", "The formula has a typing mistake, or it uses a code whose head has a higher Sequence and so has not been computed yet. Fix the formula, or lower the other head's Sequence."],
      ["Gross or net looks wrong", "A Total head only adds what came before it. Give GROSS and NET a higher Sequence than every earning and deduction they should include."],
      ["Overtime is 0", "The employee had no attendance in the period, so no overtime was measured, or their hours did not exceed worked days x daily hours."]
    ],
    tips: [
      "Test a change on one draft payslip with Compute, which shows the result without saving, before generating a whole run.",
      "Codes are matched exactly as typed in formulas, so keep them in capitals with no spaces."
    ]
  },

  "hr.runs": {
    title: "Payslip Runs",
    what: "A <b>payslip run</b> pays everyone for one period in one go. You save the run with its period, click <span class='man-key'>Generate payslips</span> to make a draft payslip for every usable running contract, review them, then click <span class='man-key'>Post all</span> to post them to the ledger. People paid from a time sheet are worked out from the in and out times of each day, which come from your time clock, by itself or from its report. The run shows a register by department, down to what is still to pay each person. It can then export a bank payment file, or a WPS salary file for banks in the Gulf.",
    when: [
      "At the end of each pay period, usually monthly.",
      "Attendance or a contract was corrected before posting, and the drafts need rebuilding.",
      "You need the file to send to the bank so staff are paid."
    ],
    how: [
      "Before you start, check <b>Employees &rsaquo; Employees</b> with the <b>Missing contract</b> filter, and make sure the month's attendance and approved time off are in. For this example, an office pays its staff for August 2026.",
      "Open <b>Employees &rsaquo; Payroll &rsaquo; Payslip Runs</b> and click <span class='man-key'>New</span>. The name shows the current month and the period covers it.",
      "Type <i>August 2026</i> as the name, and set <b>Period From</b> to 1 August 2026 and <b>Period To</b> to 31 August 2026.",
      "Click <span class='man-key'>Save</span>. You should see <i>Saved</i>, the buttons <span class='man-key'>Generate payslips</span>, <span class='man-key'>Post all</span>, <span class='man-key'>Bank file</span> and <span class='man-key'>WPS SIF</span>, and a <b>Payslips (0)</b> tab.",
      "Click <span class='man-key'>Generate payslips</span>. You should see, for example, <i>12 payslip(s) generated</i>, and one row per employee with Days, OT h, Gross, Deductions and Net.",
      "Click any row to open that payslip and check its lines. If something is wrong, fix the contract, the heads or the attendance, come back and click <span class='man-key'>Generate payslips</span> again. Do this only before posting.",
      "Click <span class='man-key'>Post all</span>. You should see <i>12 payslip(s) posted to the ledger</i>, and in the list the run now has a green <b>Done</b> badge.",
      "Open <b>Accounting &rsaquo; Accounting &rsaquo; Journal Entries</b>. You should see one entry per payslip, dated 31 August 2026, with the reference <i>Payslip</i> and the narration <i>Payroll 2026-08-01</i>.",
      "Back on the run, click <span class='man-key'>Bank file</span>. A CSV file downloads and you should see <i>12 payment line(s) exported</i>.",
      "If you pay people from the time clock, click <span class='man-key'>Import clock file</span> after saving the run. Choose the clock's Excel or CSV report. For this example, a workshop imports August for 12 people and sees <i>310 days for 12 people</i>.",
      "Next to any name marked <b>Check</b>, choose the employee it belongs to. Orbit remembers it for next month. Click <span class='man-key'>Import</span>: the payslips are made or updated at once.",
      "Click <span class='man-key'>Holiday</span>, choose 15 August and click <span class='man-key'>Mark holiday</span>, so nobody on a monthly wage is counted absent that day.",
      "If a time clock is connected in <b>Attendances &rsaquo; Time clock</b>, skip the file. Open the draft run: when new punches have arrived the payslips are worked out again by themselves, up to today.",
      "Read the <b>Check</b> column. Click each name marked <b>Pending review</b> and correct the day on their payslip, or tick <i>I checked it, the pay is right as shown</i>. Then type any <b>Advance</b> already given. <b>Net to pay</b> is what is left."
    ],
    fields: [
      ["Name", "The title box at the top, for example August 2026. Left empty, it is saved as <i>Run</i>. Used in the exported file names.", "optional"],
      ["Period From", "The first day of the pay period. Attendance and approved time off are counted from this date. Starts as the first of this month.", "optional"],
      ["Period To", "The last day of the pay period. It is also the date of the journal entries. Starts as the last day of this month.", "optional"],
      ["Payslips tab", "Shown once the run is saved: the register, by department with totals. Salary, Overtime, Deductions and Other add up to Total; Total less Advance and Paid is Net to pay.", "auto"],
      ["Shift", "The name of the shift the pay was worked out against, for people paid from a time sheet. It comes from the contract and is kept on the payslip. To use the names people know from the time clock, rename the shift in <b>Attendances &rsaquo; Shifts</b>; a draft shows the new name after <b>Generate payslips</b>. Empty for a salary structure payslip.", "auto"],
      ["Advance", "Money already given against this pay. Saved as you leave the box. It posts nothing: record the money itself in Counter or a journal voucher.", "optional"],
      ["Paid", "Part of this pay already handed over. Saved and treated the same way as Advance.", "optional"],
      ["Check", "What to look at before posting: no times this period, a day with only one punch, here for part of the period, pay below zero, or advance and paid above the pay. <b>Pending review</b> marks a payslip the clock leaves open: no times at all, or a day with one punch. The run cannot be posted while one is left.", "auto"],
      ["Status", "In the list only: Draft, or Done after Post all.", "auto"]
    ],
    buttons: [
      ["New", "Opens a new run for the current month."],
      ["Save", "Saves the name and dates and keeps the run open."],
      ["Discard", "Returns to the list without saving."],
      ["Generate payslips", "Replaces the draft payslips in this run with a new draft payslip for each running contract, using the dates as last saved. A time sheet payslip is updated where it stands, so the days, extra hours, advance and paid typed on it are kept. It is refused once any payslip in the run is posted, because that pay is already in the ledger. A contract is skipped if it has no salary structure (or no shift, for a time sheet), a wage of 0, an end date before Period From or a start date after Period To; an employee with two running salary structure contracts is paid once."],
      ["Import clock file", "Shown when someone is paid from a time sheet and nothing is posted. Reads an Excel or CSV report, or pasted rows, with a name, a date, an in time and an out time. Several punches in a day become the first in and the last out. Someone who uses two clocks under two names can be chosen for both. Days outside the period are left out, and a day corrected by hand in Orbit keeps its times."],
      ["Holiday", "Marks one date as a paid holiday for the departments you tick, or removes it. People paid by the day are not paid for it, and anyone with times that day keeps them."],
      ["Excel", "Downloads the register and every day's times as a workbook."],
      ["Post all", "Checks approval rules for payroll runs against the total net pay of the draft payslips, then posts each draft payslip to the ledger. The run is marked Done only when every payslip posted; otherwise it tells you how many are still drafts."],
      ["Bank file", "Downloads a CSV file with one line per payslip that still has something to pay: Employee, Bank Account, Email, Currency and Net Amount, which is the pay less advance and paid."],
      ["WPS SIF", "Downloads a .sif salary file for the Wage Protection System: a header with your employer WPS ID, bank code, the date and time, the salary month, the number of records, the total net pay and the currency, then one line per payslip with the WPS person ID, routing code, IBAN (or bank account), net pay and gross pay."],
      ["A payslip row", "Opens that payslip."],
      ["Delete", "On a saved run, to people with Manage rights on the Employees app. Refused while any payslip in the run is posted, because that pay is in the ledger. Otherwise, after you confirm, deletes the run and its draft payslips."]
    ],
    after: "Post all writes one journal entry per payslip in the journal with the code MISC, dated Period To: the gross pay is debited to a salary expense account, net pay credited to a salaries payable account, and deductions credited to a payroll deductions account. Employer costs, when a structure has them, are debited to the same expense account and credited to that deductions account. Net pay goes to the <b>Salaries payable</b> account chosen in Settings, Companies, the same account a Salary payment in Counter starts on, so paying the salary clears it, and deductions go to the <b>Payroll deductions</b> account chosen in the same place. The expense account is the <b>Salary expense</b> account chosen in the same place; left blank, it is chosen by name: an active expense account whose name contains salary, payroll, personnel, wage or staff (otherwise code 6000, otherwise the first expense account). A payslip that fails to post leaves nothing behind in the journal. Each payslip becomes <b>Confirmed</b>. It becomes <b>Paid</b> when the salary is paid from Counter against it. Posted payslips count in Payroll Consolidation. Payroll data is personal: the payroll screens can be switched off for a role in Settings, Roles &amp; Permissions. A payslip that keeps money back and has no Payroll deductions account set refuses to post and says so; nothing is written.",
    links: [
      { name: "Contracts", how: "Only running contracts with a structure and a wage are paid.", to: "hr.contracts" },
      { name: "Salary Heads", how: "The lines each payslip is built from.", to: "hr.heads" },
      { name: "Attendance", how: "Worked days, hours, overtime and undertime for the period.", to: "hr.att" },
      { name: "Payslips", how: "Every payslip the run made, with its lines.", to: "hr.slips" },
      { name: "Approval Rules", how: "A rule for payroll runs makes Post all wait for the named approver.", to: "approvals.rules" },
      { name: "Company Profile", how: "Holds the WPS employer ID and WPS employer bank code for the WPS file.", to: "settings.profile" },
      { name: "Journal Entries", how: "Shows the entry each posted payslip created.", to: "moves" },
      { name: "Cash Desk", how: "Pay a salary as a Salary payment and settle the payslip, which marks it Paid.", to: "cash.desk" },
      { name: "Payroll Consolidation", how: "Posted payslips across all your companies.", to: "hr.payconsol" }
    ],
    mistakes: [
      ["No running contracts. Set a contract to Running first.", "No contract in this company is Running. Open Contracts and set them to Running, or use Create for all."],
      ["Nothing to pay: (number) running contract(s) have no wage/structure or have ended.", "Every running contract has no structure, a wage of 0, or ended before the period. Fix the contracts, then generate again."],
      ["(number) payslip(s) generated - (number) skipped (no wage/structure or ended)", "Some contracts were left out for those reasons. Check the Missing contract filter and the contracts before posting."],
      ["No rows with a name and a date in this period were found.", "The file has no usable rows, or they belong to another month. Check the run's dates and that the report has a name, a date, an in and an out time."],
      ["(number) time sheet contract(s) have no shift", "Those people were left out. Open their contracts and choose a shift."],
      ["This payslip comes to less than zero, so it was not posted. Check its days and deductions.", "Absences or deductions are more than the wage. Open the payslip and correct them."],
      ["Everyone in this run is already paid in full", "Advance and Paid cover every payslip, so there is nothing to send to the bank."],
      ["Nothing was posted: (number) payslips are pending review.", "The clock left something open on those payslips. Open each name marked <b>Pending review</b>, correct the days or tick <i>I checked it, the pay is right as shown</i>, Save, then click Post all again."],
      ["No draft payslips to post", "Everything in the run is already posted, or nothing was generated yet."],
      ["Sent for approval ((currency) (amount))", "Not an error: an approval rule covers a payroll of this size. Once the approver approves it in Settings, Approvals, open the run and click Post all again."],
      ["Already awaiting approval", "The run was already sent and the approver has not decided yet."],
      ["No MISC journal to post to", "The company has no journal with the code MISC. Add one in Accounting before posting."],
      ["Need a salary/expense account and a payable account in the chart", "The chart of accounts has no active expense account or no active liability account. Add them in the Chart of Accounts."],
      ["Settings, Companies has no salaries payable account set, or that account is archived. Choose it under Accounting accounts, then post again.", "Open Settings, Companies, open this company, choose the account net pay is owed on in Salaries payable, Save, and click Post all again."],
      ["This payslip keeps money back, but Settings, Companies has no payroll deductions account set (or that account is archived). Choose it under Accounting accounts, then post again.", "Open Settings, Companies, open this company, choose the account tax and social security are owed on in Payroll deductions, Save, and click Post all again. Nothing was posted."],
      ["Post failed: Period locked on (date)", "Period To falls on or before the locked date. Ask whoever locked the period to reopen it, or use a later period."],
      ["WPS SIF exported - set the employer WPS ID + bank code in Company Profile", "The file downloaded, but its header is incomplete. Fill in both fields in Settings, Company Profile and export again."],
      ["WPS SIF exported - (number) employee(s) missing WPS ID/IBAN", "Some employees have no WPS person ID or IBAN. Fill them in on each employee record and export again before sending it to the bank."],
      ["No payslips to export", "Generate payslips first."],
      ["This run already has (number) posted payslip(s), so it cannot be generated again. Their pay is in the ledger. Start a new run for any correction.", "Generate payslips protects pay that is already posted. For a correction, create a new run for the same period with only the people and amounts that need adjusting."],
      ["(number) of (number) payslip(s) posted. The rest are still drafts: open one to see why, fix it, then click Post all again.", "Some payslips could not post, for example because an account is missing or the period is locked. The run stays open until they post."]
    ],
    tips: [
      "Save the run before generating: Generate payslips uses the dates as last saved, not what is typed on screen.",
      "A running contract that starts after Period To is skipped, so a new hire can be set up in advance without being paid early.",
      "Review the draft payslips before Post all: once one is posted, the run can no longer be regenerated."
    ]
  },

  "hr.slips": {
    title: "Payslips",
    what: "A <b>payslip</b> is one employee's pay for one period: the salary heads as lines, gross pay, total deductions and net pay, plus employer costs and cost to company when the structure has them. It goes from <b>Draft</b> to <b>Confirmed</b> (posted to the ledger) to <b>Paid</b> (settled from Counter). For someone paid from a time sheet, the payslip also shows every day of the period, with in, out, lateness and overtime, and changes as you correct a day. Most payslips are made by a payslip run; you can also make one on its own, for example the final pay of someone leaving part way through a month.",
    when: [
      "Reviewing a payslip a run generated, before posting.",
      "Paying one person outside the normal run, such as a leaver or a late starter.",
      "Printing a payslip to give to an employee.",
      "Checking which payslips are still unpaid."
    ],
    how: [
      "Open <b>Employees &rsaquo; Payroll &rsaquo; Payslips</b> and click <span class='man-key'>New</span>. For this example, a retailer pays a sales assistant who leaves on 10 September, on a 2,600 wage over 26 working days.",
      "Choose the sales assistant in <b>Employee</b>.",
      "Set <b>Period From</b> to 1 September and <b>Period To</b> to 10 September.",
      "Type 10 in <b>Worked Days</b>. On a new payslip it starts at 0, and a basic head paid per worked day pays nothing until you fill it in. Leave the overtime, undertime and leave boxes at 0.",
      "Click <span class='man-key'>Compute</span>. The <b>Salary computation</b> tab shows the lines, for example Basic salary 1,000.00 (100 a day x 10). Nothing is saved yet.",
      "Click <span class='man-key'>Save</span>. You should see <i>Saved</i> and the stage on <b>Draft</b>.",
      "Click <span class='man-key'>Confirm &amp; Post</span>. You should see <i>Confirmed &amp; posted to the ledger</i>, the stage move to <b>Confirmed</b>, and the fields lock.",
      "Click <span class='man-key'>Print</span> for a copy to hand over.",
      "Pay the salary from <b>Counter &rsaquo; Cash Desk</b> as a <i>Salary</i> payment to the employee, choosing <i>Payslip - net</i> under <b>Settle a document</b>. The payslip then shows <b>Paid</b>.",
      "For a time sheet payslip, open it from its run. For this example, a technician was sent to a customer and never punched out: type the out time on that day and see the total change. The day now says what the clock recorded.",
      "If someone came late with a good reason, tick <b>Excuse</b> on that day. If they were on paid leave, choose <i>Paid leave</i> as the day type. If they worked the night, choose <i>Night shift</i>. Click <span class='man-key'>Save and next</span> to go on to the next person."
    ],
    fields: [
      ["Employee", "Who is being paid. Only active employees are listed. Their running contract sets the wage and structure; with no running contract, another of their contracts is used.", "required"],
      ["Period From and Period To", "The pay period. Period To is the date of the journal entry. They start as this month.", "optional"],
      ["Worked Days", "Paid days worked, which prorate a per-day basic. A run fills it from attendance; on a new payslip you type it.", "optional"],
      ["Overtime Hours", "Hours beyond the expected hours. A run fills it from attendance.", "optional"],
      ["Undertime Hours", "Hours short of the expected hours, deducted by an undertime head.", "optional"],
      ["Leave Days", "Approved leave days in the period. Only a formula head using leave_days changes pay with it.", "optional"],
      ["Absent days", "Time sheet only. Work days with no times up to today, counted from the sheet. Type a number only to replace the count. With no times at all in the period, nobody is counted absent.", "optional"],
      ["Days to pay", "Time sheet, paid by the day only. The days worked, counted from the sheet. Type a number only to replace the count.", "optional"],
      ["Extra days and Extra hours", "Time sheet only. Days paid on top at the day rate, and hours added to overtime for work the clock did not see. Extra hours can be negative.", "optional"],
      ["Other amount and Reason", "Time sheet only. A bonus, or a deduction with a minus sign, and the words printed for it.", "optional"],
      ["Advance, Paid and Net to pay", "Time sheet payslips, and every payslip in its run. What was already given, and what is left. They post nothing.", "optional"],
      ["The days", "Time sheet only. In, out, day type (Work, Night shift, Day and night, Holiday, Paid leave, Absent), lateness and overtime in hours, Excuse and a note. Approved paid or sick time off fills in by itself.", "optional"],
      ["Night shift", "Day type for someone who worked the night instead of the day. It counts as one full day, with no lateness and no overtime, whatever the punches say. On a day off, a person on a monthly wage gets one extra day at the day rate.", "optional"],
      ["Day and night", "Day type for someone who worked the day and then the night. The day counts as usual, without overtime, and the night adds one extra day at the day rate. For example, a baker on 26 a day who does both gets 52 for that date.", "optional"],
      ["Pending review", "Time sheet only. Shown when the clock has no times for the period, or a day has one punch. The payslip cannot be posted until you correct the days or tick <i>I checked it, the pay is right as shown</i>, then Save. If another day becomes unclear later, it is asked again.", "auto"],
      ["Salary computation", "The lines, grouped as Earnings, Gross, Deductions, Total deductions and Net pay, then Employer costs, Total employer cost and Cost to company when there are any.", "auto"]
    ],
    buttons: [
      ["New", "Opens a blank payslip for the current month."],
      ["Save", "Computes the payslip from the contract and heads and saves it with its lines."],
      ["Discard", "Returns to the list without saving."],
      ["Compute", "Shown on a draft. Shows the lines for the figures on screen without saving anything."],
      ["Confirm &amp; Post", "Shown on a draft. Computes, saves and posts the payslip to the ledger, making it Confirmed and locked. It goes through the same payroll approval as a run."],
      ["Save and next", "Time sheet only. Saves and opens the next person in the run."],
      ["Fill normal hours", "Time sheet only. Gives every empty work day up to today the shift's own hours, for people who do not punch a clock. Clear the days they were absent, then Save."],
      ["Print", "Shown on a saved payslip. Prints a branded payslip with earnings, deductions, employer costs, gross, deductions, net pay and cost to company, as last saved."],
      ["Filters", "Draft, Confirmed or Paid."],
      ["Group By", "Group by Status."],
      ["Delete", "On a draft payslip, to people with Manage rights on the Employees app. Deletes it after you confirm. A confirmed or paid payslip cannot be deleted, because its pay is in the ledger."]
    ],
    after: "Confirm &amp; Post writes the same journal entry as a payslip run: gross pay debited to the <b>Salary expense</b> account, net pay credited to the <b>Salaries payable</b> account from Settings, Companies, and deductions and any employer costs credited to the <b>Payroll deductions</b> account from the same place, in the journal with the code MISC. There is no Edit or reverse on a posted payslip, and only a draft can be deleted. A Salary payment in Counter that settles the payslip marks it Paid. Confirmed and Paid payslips count in Payroll Consolidation, and a privacy export of the employee includes all their payslips. Only people whose role shows Salaries can read payslips, apart from each person's own; the payroll screens also follow the Payroll part of the Employees module in each role.",
    links: [
      { name: "Payslip Runs", how: "Makes and posts payslips for everyone at once.", to: "hr.runs" },
      { name: "Contracts", how: "The wage, structure, days and hours behind every payslip.", to: "hr.contracts" },
      { name: "Salary Heads", how: "Each line on the payslip is one head.", to: "hr.heads" },
      { name: "Cash Desk", how: "Record the salary payment and settle the payslip to mark it Paid.", to: "cash.desk" },
      { name: "Journal Entries", how: "See what a posted payslip wrote to the ledger.", to: "moves" },
      { name: "Roles &amp; Permissions", how: "Switch the Payroll part off for roles that should not see pay.", to: "settings.roles" }
    ],
    mistakes: [
      ["Pick an employee", "No employee is chosen. Pick one."],
      ["This employee has no contract. Create one under Contracts.", "The employee has no contract at all. Create one, with a structure and wage, first."],
      ["This person is paid from a time sheet. Open Payslip Runs and generate the run for the period: their payslip is made there.", "A time sheet payslip belongs to a run. Create or open the run for the period and click Generate payslips."],
      ["Saved, not posted: this payslip is pending review. Correct the days, or tick that the pay is right as shown.", "A day has only one punch, or there are no times. Fix the day marked <i>One punch is missing</i>, or tick the box at the top, then post again."],
      ["Someone is counted absent on a day they worked", "The clock has no times for that day. Type the in and out times, or choose Holiday or Paid leave as the day type."],
      ["The contract's salary structure has no heads.", "The contract's structure is empty, or the contract has no structure. Add heads on Salary Heads, or choose a structure on the contract."],
      ["Basic salary shows 0.00", "Worked Days is 0. Type the days worked and compute again."],
      ["Need a salary/expense account and a payable account in the chart", "The chart has no active expense or liability account. Add them in the Chart of Accounts."],
      ["Settings, Companies has no salaries payable account set, or that account is archived. Choose it under Accounting accounts, then post again.", "Open Settings, Companies, open this company, choose the account net pay is owed on in Salaries payable, Save, and click Confirm &amp; Post again."],
      ["This payslip keeps money back, but Settings, Companies has no payroll deductions account set (or that account is archived). Choose it under Accounting accounts, then post again.", "Open Settings, Companies, open this company, choose the account tax and social security are owed on in Payroll deductions, Save, and click Confirm &amp; Post again. Nothing was posted."],
      ["No MISC journal to post to", "The company has no journal with the code MISC. Add one before posting."],
      ["Post failed: Period locked on (date)", "Period To is on or before the locked date. Reopen the period, or use a later date."],
      ["Save failed", "The change to an existing payslip was refused, for example because your role cannot edit the Employees app."],
      ["A payslip you edited has disappeared", "Its run was generated again, which remakes every salary structure payslip in the run. Make changes after the last generate, or on the contract and heads. What you type on a time sheet payslip is kept."]
    ],
    tips: [
      "Set Salaries payable and Payroll deductions in Settings, Companies once: payslips credit net pay to the first and tax, social security and employer costs to the second, and a Salary payment in Counter starts on the first, so the amount owed clears when the salary is paid.",
      "A posted payslip cannot be changed. If it was wrong, correct the books with a journal entry and pay the difference on the next payslip."
    ]
  },

  "hr.eos": {
    title: "End of Service",
    what: "End of Service works out the <b>gratuity</b> (end-of-service benefit) owed to an employee on their last working day, from their contract's start date and monthly wage and your company's gratuity rule. The result is a printable settlement sheet. It covers gratuity only: it does not add unpaid salary or unused leave, post anything to the accounts, or pay anyone.",
    when: [
      "Someone resigns or is let go and you need their gratuity figure.",
      "You want to estimate what you would owe someone today.",
      "Setting up the company's rule to match your country's labour law."
    ],
    how: [
      "Check the employee's contract has a <b>Start Date</b> and the right <b>Monthly Wage</b>. For this example, a contractor in the UAE settles a site engineer who started on 1 March 2019 on a 3,000 basic.",
      "Open <b>Employees &rsaquo; Payroll &rsaquo; End of Service</b>. The rule bar shows the defaults: day rate = basic divided by 30, 21 days a year for the first 5 years, then 30 days a year.",
      "If your law is different, change the four numbers and click <span class='man-key'>Save as company default</span>. You should see <i>Gratuity rules saved as this company's default</i>.",
      "Set the date box to the last working day, 31 August 2026.",
      "Choose the engineer in the employee picker. The sheet calculates as soon as you pick; click <span class='man-key'>Calculate</span> after changing the date or the rule.",
      "You should see Years of service 7.50, Last basic salary 3,000.00 and Daily rate 100.00.",
      "Under the gratuity heading you should see the first 5 years: 105.0 days, 10,500.00, and beyond 5 years: 75.1 days, 7,505.13, with a Total end-of-service gratuity of 18,005.13.",
      "Click <span class='man-key'>Print</span> to keep a copy with the leaver's file.",
      "Record the payment in the accounts yourself, then set the contract to Expired and archive the employee."
    ],
    fields: [
      ["Employee", "The person leaving. Only active employees are listed, so calculate before archiving them.", "required"],
      ["Last working day", "The date box. Service is counted from the contract start date to this day, in years of 365.25 days including part years. Starts as today.", "optional"],
      ["Day rate = basic divided by", "The divisor for the daily rate. Starts at 30; blank is treated as 30.", "optional"],
      ["Days per year for the first years", "Gratuity days earned for each year up to the cap. Starts at 21.", "optional"],
      ["Years (the cap)", "How many years the first rate applies to. Starts at 5.", "optional"],
      ["Days per year after", "Gratuity days for each year beyond the cap. Starts at 30.", "optional"],
      ["Settlement sheet", "Contract start, last working day, years of service, last basic salary, daily rate, the two parts and the total. The basic is the contract's whole Monthly Wage.", "auto"]
    ],
    buttons: [
      ["Calculate", "Works out the settlement for the chosen employee and date."],
      ["Print", "Opens your browser's print window for the screen."],
      ["Save as company default", "Saves the four rule numbers for this company, so they are filled in next time for everyone."]
    ],
    after: "Nothing is posted, paid or changed on the employee or contract. Saving the rule stores it in the company's profile. The sheet uses the running contract, or another contract of the employee if none is running. If your structure has an employer cost head for a monthly end-of-service provision, the total here is not reduced by what has already been provided; deduct it yourself when you settle.",
    links: [
      { name: "Contracts", how: "The start date and monthly wage come from the contract.", to: "hr.contracts" },
      { name: "Salary Heads", how: "An employer cost head can build a monthly end-of-service provision.", to: "hr.heads" },
      { name: "Employees", how: "Archive the leaver once settled.", to: "hr.emp" }
    ],
    mistakes: [
      ["Pick an employee", "No employee is selected. Choose one."],
      ["This employee has no contract with a start date. Set a contract start date under Contracts.", "Their contract has no Start Date, or they have no contract. Fill it in and calculate again."],
      ["Could not save: (reason)", "The rule could not be saved, usually because your role cannot change company settings."],
      ["The leaver is not in the picker", "They have already been archived. Set them back to Active, calculate, then archive again."]
    ],
    tips: [
      "If part of the monthly wage is allowances that your law leaves out of gratuity, the sheet still uses the whole wage: work out the adjustment yourself."
    ]
  },

  "hr.payconsol": {
    title: "Payroll Consolidation",
    what: "A group view of payroll cost across every company you belong to. For each company it adds up the gross pay, employer cost, total cost and net pay of all <b>posted</b> payslips (Confirmed or Paid), converts them into the group's reference currency at the latest exchange rate, and totals the group. It covers every posted payslip ever, not one period.",
    when: [
      "You run several companies and want the total payroll bill in one currency.",
      "Comparing staff cost between companies in the group."
    ],
    how: [
      "Post the payslips in each company first. For this example, a group owns a restaurant company in Lebanon and a catering company in Dubai.",
      "Make sure <b>Accounting &rsaquo; Configuration &rsaquo; Exchange Rates</b> has a rate for each company currency that differs from the group currency.",
      "Open <b>Employees &rsaquo; Payroll &rsaquo; Payroll Consolidation</b>. You should see <i>Consolidating payroll across 2 entities...</i> and then the report.",
      "Read one row per company: Entity, Cur, the rate used, Gross (a foreign company also shows its own-currency gross above), Employer cost, Total cost and Net.",
      "Check the <b>Total</b> row for the group in the reference currency.",
      "If a yellow banner names a currency, add that rate and open the screen again.",
      "Click <span class='man-key'>Print</span> for a copy."
    ],
    fields: [
      ["Rate", "The latest rate for that company's currency from Exchange Rates, or 1.0000 for a company already in the reference currency.", "auto"],
      ["Gross, Employer cost, Total cost, Net", "Sums of the company's Confirmed and Paid payslips, converted. Total cost is gross plus employer cost.", "auto"]
    ],
    buttons: [
      ["Print", "Opens your browser's print window for the report."]
    ],
    after: "Nothing changes: the report only reads. Draft payslips are left out. The same latest rate is applied to every payslip, whatever its date.",
    links: [
      { name: "Payslip Runs", how: "Payslips only count once they are posted.", to: "hr.runs" },
      { name: "Exchange Rates", how: "The rates used to convert each company.", to: "rates" },
      { name: "Payslips", how: "The payslips behind each company's figures.", to: "hr.slips" }
    ],
    mistakes: [
      ["No exchange rate for (currency) - those entities are shown 1:1. Add a rate under Accounting > Exchange Rates.", "A company's currency has no rate, so its figures were added unconverted. Add the rate and reopen the report."],
      ["No posted payslips yet.", "No company has a Confirmed or Paid payslip. Post a payslip run first."],
      ["The figures are far bigger than one month", "The report adds every posted payslip ever. For one month, look at that month's payslip runs."],
      ["A company is missing", "Only companies you are a member of are included."]
    ],
    tips: [
      "Employer cost is only filled in when your salary structures have employer cost heads."
    ]
  },

  "hr.trips": {
    title: "Business trips",
    what: "A business trip is one journey by an employee for the company: who travels, why, where, the dates, the flight booking and the hotel. When an airline e-ticket email arrives in the Inbox, Orbit reads the booking reference, ticket number, route, dates and fare, matches the passenger to an employee and fills in the trip. Costs the employee paid become an expense claim from the trip.",
    when: [
      "Someone is sent to a site, a client or a trade fair.",
      "An airline or travel agent e-ticket arrives by email.",
      "You need to know who is away and when, or what travel cost on a project."
    ],
    how: [
      "Open <b>Employees &rsaquo; Expenses &rsaquo; Business trips</b> and click <span class='man-key'>New</span>. For this example, a site engineer flies to a client meeting.",
      "Type <i>Client meeting on site</i> in <b>Purpose</b>, choose the engineer in <b>Employee</b> and type the city in <b>Destination</b>.",
      "Set <b>Departs</b> and <b>Returns</b>, and choose the <b>Project</b> if the trip is for one.",
      "Type the <b>Carrier</b>, <b>Reservation code</b>, <b>Ticket number</b> and <b>Fare</b> from the ticket, then set <b>Status</b> to Booked.",
      "Click <span class='man-key'>Save</span>. You should see <i>Saved</i> and the trip in the list with a <b>Booked</b> badge."
    ],
    fields: [
      ["Purpose", "Why the trip is made, in a few words.", "required"],
      ["Employee", "Who travels. Choose from active employees, or leave empty and type a name in Traveller for a visitor.", "optional"],
      ["Traveller", "The passenger name as on the ticket. Filled from the employee when empty.", "optional"],
      ["Destination", "The city or site visited.", "optional"],
      ["Route", "The airports in order, such as BEY-MUC-BEY.", "optional"],
      ["Project", "The project the trip is for, so its cost can be traced.", "optional"],
      ["Departs", "The departure date.", "optional"],
      ["Returns", "The return date. It cannot be before Departs.", "optional"],
      ["Status", "Planned, Booked, Travelling, Done or Cancelled.", "optional"],
      ["Carrier", "The airline or travel agent.", "optional"],
      ["Reservation code", "The six-character airline booking reference.", "optional"],
      ["Ticket number", "The 13-digit e-ticket number.", "optional"],
      ["Fare", "The ticket price.", "optional"],
      ["Currency", "The currency of the fare.", "optional"],
      ["Hotel", "Where the traveller stays.", "optional"],
      ["Number", "TRP/year/nnnn, given on first save.", "auto"]
    ],
    buttons: [
      ["New", "Opens a new trip."],
      ["Save", "Saves the trip."],
      ["Create expense claim", "Shown on a saved trip with an employee and no claim yet. Creates a draft expense claim for the fare, linked to the trip."],
      ["Delete", "Deletes the trip. Its expense claim, if any, stays."],
      ["Filters", "Coming up, No purpose yet, or Not claimed (a fare but no expense claim)."],
      ["Group By", "Group by Traveller, Project or Year."]
    ],
    after: "Saving a trip does not post anything to the accounts. The expense claim it creates follows the normal Expenses steps (approve, then post). Emails linked to the trip show in its Correspondence block.",
    links: [
      { name: "Expenses", how: "Where the claim created from a trip is approved and posted.", to: "hr.exp" },
      { name: "Inbox", how: "Where e-ticket emails arrive and are linked to trips.", to: "mail.inbox" }
    ]
  },
  "hr.exp": {
    title: "Expenses",
    what: "Expenses are costs an employee paid out of their own pocket for the business, such as a taxi, a small purchase or a hotel, that the company owes back. A claim is saved as a draft, then approved, then posted to the accounts as an amount owed. Paying the employee back is done separately.",
    when: [
      "An employee hands in a receipt.",
      "A manager approves claims.",
      "Approved claims need to go into the books."
    ],
    how: [
      "Open <b>Employees &rsaquo; Expenses</b> and click <span class='man-key'>New</span>. For this example, a clinic's receptionist bought printer ink for 45.00.",
      "Type <i>Printer ink for reception</i> in <b>Description</b> and choose the receptionist in <b>Employee</b>.",
      "Type 45 in <b>Amount</b> and set <b>Date</b> to the date on the receipt.",
      "Click <span class='man-key'>Save</span>. You should see <i>Saved</i> and the claim in the list with a <b>Draft</b> badge.",
      "Open the claim and click <span class='man-key'>Approve</span>. You should see <i>Approved</i> and a green <b>Approved</b> badge.",
      "Open it again and click <span class='man-key'>Post to accounts</span>. You should see <i>Posted to accounts - now a payable to reimburse</i>; opening it now shows a <b>Posted</b> badge.",
      "Open <b>Accounting &rsaquo; Accounting &rsaquo; Journal Entries</b>. You should see an entry <i>Staff expense: Printer ink for reception</i> with 45.00 debited to an expense account and 45.00 credited to a payable account.",
      "Pay the receptionist back and record that payment in the accounts."
    ],
    fields: [
      ["Description", "What the expense was for, for example Site travel or Materials. It becomes the narration of the journal entry.", "required"],
      ["Employee", "Who paid and is owed. Only active employees are listed.", "required"],
      ["Amount", "The total spent, in the company currency. A claim of 0 cannot be posted.", "optional"],
      ["Date", "When the expense was incurred. It is the date of the journal entry. Starts as today.", "optional"],
      ["Status", "In the list only: Draft, Approved or Posted.", "auto"]
    ],
    buttons: [
      ["New", "Opens the New expense box."],
      ["Save", "Saves the claim. A new claim is saved as a draft. Save does not stop you changing an approved or posted claim."],
      ["Cancel", "Closes without saving."],
      ["Approve", "Shown on a saved claim that is not yet approved. Checks approval rules for expenses against the amount as last saved, then marks the claim Approved."],
      ["Post to accounts", "Shown on an approved claim not yet posted. Posts it to the ledger and marks it Posted."],
      ["Filters", "To submit (drafts), Approved, or Posted."],
      ["Group By", "Group by Employee or by Month."],
      ["Select", "Tick rows to export or delete several claims."]
    ],
    after: "Posting writes one journal entry in the journal with the code MISC, dated the expense date: the amount is debited to an active expense account whose name contains travel, expense, sundry, misc, admin or staff (otherwise code 6500, otherwise the first expense account), and credited to account code 4000 (otherwise the first liability account). The credit line does not name the employee. Orbit does not pay the claim back for you. Creating, approving and posting claims is written to the Activity log.",
    links: [
      { name: "Approval Rules", how: "A rule for expenses above an amount makes Approve wait for the named approver.", to: "approvals.rules" },
      { name: "Approvals", how: "Where the approver signs off a claim sent to them.", to: "approvals.inbox" },
      { name: "Journal Entries", how: "Shows the entry a posted claim created.", to: "moves" },
      { name: "Chart of Accounts", how: "Where the expense and payable accounts used for posting live.", to: "accounts" }
    ],
    mistakes: [
      ["Description required", "The Description box is empty. Say what the expense was for."],
      ["Add an employee first", "There are no active employees. Add one in Employees."],
      ["Sent for approval ((currency) (amount))", "Not an error: an approval rule covers this amount. Once it is approved in Settings, Approvals, open the claim and click Approve again."],
      ["Already awaiting approval", "The claim was already sent and the approver has not decided."],
      ["The expense amount is zero.", "The claim was saved with an amount of 0. Enter the amount, save, and post again."],
      ["Need an expense account and a payable (4000) in the chart of accounts.", "The chart has no active expense account or no liability account. Add them in the Chart of Accounts."],
      ["No MISC journal to post to.", "The company has no journal with the code MISC. Add one before posting."],
      ["Post failed: Period locked on (date)", "The expense date is on or before the locked date. Nothing is left in the journal. Use a later date, or ask for the period to be reopened, then post again."],
      ["The expense is in the ledger, but it could not be marked Posted: (reason). Do not post it again.", "The journal entry was posted but the claim kept its old status. Check Journal Entries for Staff expense: (description) and do not click Post to accounts again."]
    ],
    tips: [
      "Save before clicking Approve if you changed the amount: the approval check uses the amount last saved.",
      "Deleting a posted claim leaves its journal entry in the books, so do not delete claims once posted."
    ]
  },

  "rec.applicants": {
    title: "Applicants",
    what: "Applicants are people who have applied to work for you, tracked through the hiring stages <b>New</b>, <b>Screening</b>, <b>Interview</b>, <b>Offer</b>, <b>Hired</b> and <b>Rejected</b>. Each applicant has contact details, the job position applied for, where they came from, a rating, the date applied, their CV and notes. People who apply through your website form (set up on <b>Recruitment &rsaquo; Application forms</b>) arrive here by themselves on <b>New</b>, with every answer they gave and their CV attached. The list opens as a spreadsheet: every applicant in one scrolling grid with row numbers, the date and name kept on screen as you scroll sideways, and no pages. Sort, filter and group any column, and show one column per form question from the column chooser. The kanban view shows the pipeline stage by stage.",
    when: [
      "A CV or application arrives by email or by hand. Website applications need nothing from you: they appear on their own.",
      "After a screening call or interview, to move the person on and note what you thought.",
      "Reviewing everyone in the pipeline for a position."
    ],
    how: [
      "Make sure the role exists on <b>Recruitment &rsaquo; Job Positions</b>. For this example, a restaurant is hiring a sous chef.",
      "Open <b>Recruitment &rsaquo; Applicants</b> and click <span class='man-key'>New</span>.",
      "Type the person's name in the <b>Applicant name</b> box at the top, then their <b>Email</b> and <b>Phone</b>.",
      "Choose <i>Sous chef</i> in <b>Job position</b> and type <i>Referral</i> in <b>Source</b>.",
      "Paste the address of their CV in <b>CV link</b>. <b>Applied date</b> already shows today.",
      "Click <span class='man-key'>Save</span>. You should see <i>Saved</i> and the stage bar at the top on <b>New</b>.",
      "After the interview, set <b>Rating (1-5)</b> to 4, write your notes, and click <span class='man-key'>Move to Interview</span>. You should see <i>Moved to Interview</i>. The stage bar now shows Interview, with the stages before it marked as passed.",
      "Back on the list, which opens as a spreadsheet, type <i>sous</i> in Search to keep the sous chef applicants, copy the word <i>Screening</i> from anywhere, click the first Stage cell, hold Shift and click the last one, and press Ctrl+V. Orbit asks whether to paste into those cells; say OK and you should see <i>3 records saved</i> (one per applicant) and every Stage cell on Screening.",
      "On the list, switch to the kanban view to see everyone by stage.",
      "When you hire them, click <span class='man-key'>Hire</span>, then add them as an employee in Employees. Hiring does not create the employee for you."
    ],
    fields: [
      ["Applicant name", "The box at the top of the form.", "required"],
      ["Email", "Their email address. Searchable from the list.", "optional"],
      ["Phone", "Their phone number.", "optional"],
      ["Job position", "The role they applied for, from Job Positions.", "optional"],
      ["Stage", "New, Screening, Interview, Offer, Hired or Rejected. A new applicant starts on New. Change it here and Save, or use the stage buttons at the top.", "optional"],
      ["Source", "Where they came from, for example LinkedIn or a referral. Used by the Source grouping.", "optional"],
      ["Score", "Filled in by itself for applicants from an application form that gives score points: the points their answers earned. Sort the list by Score to see the best matches first.", "auto"],
      ["Rating (1-5)", "Your overall score, shown as stars. For a scored application form it starts as the Score turned into stars; you can change it. 0 means not rated; anything above 5 is saved as 5.", "optional"],
      ["Applied date", "When they applied. Starts as today.", "optional"],
      ["CV link", "A web address where their CV is stored, if it is kept somewhere else.", "optional"],
      ["Notes", "Interview notes and anything else worth keeping.", "optional"],
      ["Application", "Shown on an applicant who applied through a website form: every question in the form's order with their answer, and when they sent it. Read only, so the record of what they told you stays as they wrote it.", "auto"],
      ["CV and documents", "Files attached to the applicant. A website applicant's CV is already here. Click a file to view it in Orbit; use Add to attach more.", "optional"]
    ],
    buttons: [
      ["New", "Opens a blank applicant."],
      ["Save", "Saves and keeps the applicant open."],
      ["Discard", "Returns to the list without saving."],
      ["Move to (stage), Hire, Reject", "Shown on a saved applicant, one button for every stage except the current one. Saves what is on screen and moves the applicant to that stage in one click."],
      ["Delete", "Shown on a saved applicant to people who can manage the Recruitment app. Asks you to confirm, then deletes the record."],
      ["Filters", "One filter per stage, and From the website for applicants who used an application form."],
      ["Group By", "Group by Stage, Position or Source."],
      ["Columns", "The column chooser on the list adds a column for any question of your application forms (salary, experience, availability...). Drag headings to reorder them, and use Rename heading in a column's menu to give it a shorter name. Make this everyone's layout, at the bottom of Columns, gives every colleague the same columns, order, widths and headings; Use the layout shared with everyone puts it back after you have changed yours. Age is worked out from the date of birth, in whole years. Click a column heading to sort it, filter it to some values, or group by it. Click a Stage, Rating, Name, Email, Phone or Notes cell to change it in place."],
      ["Address columns", "An address answer fills Country, State, District (Lebanon: Matn, Keserwan, Koura...), City and Street address (street, building, floor). The website form asks for the district after the governorate. For applicants from the old Excel sheet these were read from what they typed under Location, which stays in its own column as they wrote it."],
      ["Phone number", "Shown one way for everyone, by country: +961 3 123 456, +961 70 570 833, +966 54 551 1100. A plain 7 or 8 digit number is read as Lebanese. A number that cannot be placed is shown as typed; the original of a tidied number is kept under Phone (as typed)."],
      ["Your column settings", "Hidden columns, widths, order, headings, sort, filters and the view you picked are saved with your account, not only in this browser, so they are there when you sign in on another browser, computer or phone. Each person has their own; Make this everyone's layout is how to give the whole company one."],
      ["Filter by condition", "In any column's menu, on every list and spreadsheet in Orbit. Pick a condition such as Greater than, Less than or equal to, Is between, Text contains or Is empty, type the value (two values for Is between), then Apply filter. Example: Expected salary, Is between, 600 and 1000. Numbers and dates compare as numbers and dates. It works together with Filter by values below it, shows as a chip above the list, and is still there the next time you open the screen. Clear in the menu, or the x on the chip, removes it."],
      ["Spreadsheet view", "The grid button beside the list button, and how Applicants opens. Click a cell to select it; the bar above the grid shows its whole text, which is how long answers are read. Drag, or hold Shift with the arrow keys, to select a range: the bottom bar counts the cells and adds up number columns. Type in a Name, Stage, Rating, Email, Phone or Notes cell to overwrite it, or press Enter, F2 or double-click to change it, and it saves when you press Enter or Tab. Delete clears the selected cells. Ctrl+C copies the selection to paste into Excel or Google Sheets; Ctrl+V pastes back into those columns, and a single copied value, such as Rejected, fills the whole selection. Double-clicking a cell that cannot be edited, or the arrow beside a row number, opens the applicant. Freeze, at the bottom, sets how many columns stay on screen when you scroll sideways. Answers from the application form are read only and have a light grey background; the Status, Description and History columns brought over from the old Excel sheet are notes about the person and can be typed in. Position group sorts everyone into your company's short list of roles (Accounting, Procurement, Estimator and so on) from the words in the position they typed, so one filter catches every spelling; pick another group in the cell when the guess is wrong, or pick (from the position) to go back to the guess. Status is picked from a list (To call, Pending, Interview, AlgRej, AppRej and so on). The row of the selected cell is tinted so you can follow it across the sheet. Drag a heading sideways onto another to move the column. A column's menu sets its heading colour, and Make this everyone's layout shares the colours too. Newest applications come first."],
      ["Kanban", "Shows applicants as cards on a board, each with name, email, source and rating."]
    ],
    after: "Nothing changes in the accounts or in other apps. A hired applicant is not turned into an employee, and does not change the headcount on Job Positions. Applicants are personal data: the privacy tools in Settings look people up as contacts, employees or leads, and erasing a person there also clears the same email address on applicants. Nothing deletes old applicants automatically, so delete them when you no longer need them.",
    links: [
      { name: "Job Positions", how: "The roles applicants are filed against. A website applicant whose position answer matches a role's name is filed against it.", to: "hr.jobs" },
      { name: "Application forms", how: "The questions your website asks. Each application lands here.", to: "rec.forms" },
      { name: "Employees", how: "Add a hired applicant here by hand.", to: "hr.emp" },
      { name: "Privacy &amp; data requests", how: "Answer a request to see or delete what you hold about someone.", to: "settings.privacy" }
    ],
    mistakes: [
      ["Enter the applicant's name", "The name box is empty. Type their name."],
      ["Save failed", "The change to an existing applicant was refused, for example because your role cannot edit the Recruitment app."],
      ["A rejected applicant shows every stage as passed", "The stage bar has no Rejected step. The Stage column in the list shows Rejected."]
    ],
    tips: [
      "Always fill in the email: it is how the privacy tools find the person if they ask what you hold."
    ]
  },

  "rec.forms": {
    title: "Application forms",
    what: "An <b>application form</b> is the job application your website shows: its sections, questions, help text, choices, which questions are required, and questions that only appear after a certain answer. When someone sends it, Orbit creates an applicant on <b>New</b> with every answer and the CV attached, so nobody copies anything from email or a spreadsheet. One form can serve every role (with a Position question), or you can keep one per role.",
    when: [
      "You want applications from your website to go straight into Applicants.",
      "A question changes, for example a new role in the Position list.",
      "You open or close hiring: Published shows the form, Draft hides it."
    ],
    how: [
      "Open <b>Recruitment &rsaquo; Application forms</b> and click <span class='man-key'>New</span>. It starts with Full name, Email, Phone and CV. For this example, a hotel is hiring front desk and housekeeping staff.",
      "Click <span class='man-key'>Add question</span>, type <i>Position</i>, choose <i>Choice (pick one)</i>, type <i>Front desk</i> and <i>Housekeeping</i> on two lines in <b>Choices</b>, tick <b>Required</b>, and set <b>Fills the applicant's</b> to <i>Position applied for</i>. To keep that list in step with what you are hiring for, tick <b>Use the open positions (Website &rsaquo; Careers) as the choices</b>: the form then lists the positions published under Careers, so one general title (Procurement Officer) covers however many job ads you run for it, and the choices you typed are used only when nothing is published. For a photo, add a <i>File upload</i> question, allow <i>jpg,jpeg,png</i> and tick <b>Take a photo with the camera</b>: on a phone the front camera opens at once, and on a computer the applicant presses <b>Use my camera</b> and <b>Take photo</b>. The picture arrives with the applicant's documents. For where people live, add an <i>Address</i> question: the applicant picks the country, then the state or governorate, then types or picks the town from the list, and adds street, building and floor. The Applicants list gets a column for the whole address and one each for country, state and city, so you can filter by area. Set <b>Country chosen first</b> to your own country's two-letter code (LB, FR, US...). A question you no longer want to ask can be ticked <b>Retired</b>: it leaves the form, but old answers keep their column and their score.",
      "Add <i>Languages spoken</i> as <i>Choice (pick several)</i>, then set its <b>Show only when</b> to <i>Position</i> and type <i>Front desk</i> under it. Only front desk applicants will see it.",
      "Use the arrows to put the questions in order and <span class='man-key'>Add section</span> to start a new part with its own title and help text.",
      "Set <b>Published</b> to <i>Published</i> and click <span class='man-key'>Save</span>. You should see <i>Saved</i> and the website snippet under the questions.",
      "Click <span class='man-key'>Copy snippet</span> and paste it into your careers page, or send people the link from <span class='man-key'>Open the form page</span>.",
      "Send a test application, then open <b>Applicants</b>: it is there on New, with the answers and the CV. Delete the test when done."
    ],
    fields: [
      ["Form title", "The box at the top. Shown as the form's heading unless the website hides it.", "required"],
      ["Published", "Draft or Published. Only a published form can be opened or sent from a website.", "optional"],
      ["Form code", "A short name such as apply, used by the snippet and the link to pick this form. Two forms in one company cannot share a code.", "required"],
      ["Intro", "Text above the questions, for example what happens after applying.", "optional"],
      ["Thank-you message", "What the applicant sees after sending.", "optional"],
      ["Question", "What you ask. Every question needs one.", "required"],
      ["Answer type", "Short answer, Long answer, Email, Phone, Number, Date, Choice (pick one), Choice (pick several), Dropdown, Rating, File upload, or Section heading to start a new part.", "required"],
      ["Column", "Shows this answer as its own column on the Applicants list from the start. Every other question can still be added from the list's column chooser.", "optional"],
      ["Required", "The form will not send until it is answered. A question that is hidden by its Show only when rule is never required.", "optional"],
      ["Help text", "Smaller text under the question, for example the format you expect.", "optional"],
      ["Choices", "For choice and dropdown questions: one choice per line. Tick Add Other to let people type their own.", "optional"],
      ["Lowest, Highest", "For Number: answers outside this range are refused.", "optional"],
      ["Allowed file types, Max size, Max files", "For File upload: for example pdf,doc,docx, up to 10 MB, 1 file. The file is attached to the applicant.", "optional"],
      ["Fills the applicant's", "Which answer becomes the applicant's name, first or last name, email, phone or position. Mark these so the Applicants list shows them in its own columns.", "optional"],
      ["Score points for everyone", "Points every applicant gets, added to the points they earn from their answers.", "optional"],
      ["Score points", "On a choice, number, date or rating question: the points an answer earns. For choices, list the answers that earn them; for numbers, give a below and/or above limit (for example below 851 for a salary); for a birth date, an age under which the points apply. The applicant's Score is the sum, and their star rating is the score out of the most a form can give, turned into 5 stars. Saving the form re-scores everyone who used it.", "optional"],
      ["Show only when", "Shows this question (or a whole section) only when an earlier choice question has one of the answers you list, one per line.", "optional"]
    ],
    buttons: [
      ["New", "Starts a form with name, email, phone and CV questions."],
      ["Add question, Add section", "Adds a question or a section heading at the end."],
      ["Up and down arrows", "Move a question."],
      ["&times;", "Removes a question. Rules that depended on it are cleared."],
      ["Save", "Saves the form. Changes show on the website at once."],
      ["Copy snippet", "Copies the two lines to paste into your website."],
      ["Open the form page", "Opens the form on its own page, to share as a link."],
      ["Delete", "Deletes the form. Applicants who used it keep their answers."]
    ],
    after: "Each application creates an applicant on New with Source <i>Website</i>, its answers, and the CV as an attached file. If the position answer matches a Job Position's name it is filed against that role. Spam is held back by a hidden trap field, a minimum time to fill the form, a limit of one application per email every 10 minutes and a cap per hour. Files only go into the applicant they belong to and are private to your company.",
    links: [
      { name: "Applicants", how: "Where applications land.", to: "rec.applicants" },
      { name: "Job Positions", how: "Name positions the same as your Position choices so applicants are filed against them.", to: "hr.jobs" }
    ],
    mistakes: [
      ["Every question needs a title", "A question has an empty title box. Type the question or remove it."],
      ["Add choices to: (question)", "A choice or dropdown question has no choices. Add one per line."],
      ["Another form already uses the code", "Change the Form code."],
      ["This application form is not available (on the website)", "The form is on Draft, or the snippet's form code does not match. Publish it, or copy the snippet again."]
    ],
    tips: [
      "Ask only what you will use. Every question is personal data you have to look after.",
      "Changing a question's wording keeps earlier answers under it; removing a question keeps them on the applicant too."
    ]
  },

  "tips.pools": {
    title: "Tip pools",
    what: "Tips taken on a card are the company's money until they are handed over, so they are something you owe, not income. A <b>tip pool</b> covers a period, gathers what was actually taken in that period, and splits it between the people who worked it. Paying it out clears what you owe them. The screen holds three figures: card tips, the cash jar as the staff declared it, and the service charge, with a say on whether the house shares that last one.",
    when: [
      "Every week or fortnight, whenever you hand tips over.",
      "A member of staff asks what they are owed, and on what basis.",
      "You want the service charge treated differently from the tips.",
      "Month end, to see that the tips account has been cleared and nothing is quietly owed."
    ],
    how: [
      "Open <b>Employees &rsaquo; Payroll &rsaquo; Tip pools</b> and click <span class='man-key'>New</span>. For this example a cafe shares last week's tips between the people who worked it.",
      "<b>From</b> and <b>To</b> are filled in as the last seven days. Leave <b>Store</b> on every store, or pick one branch.",
      "Leave <b>Split</b> on <i>By hours worked</i>. That is the usual rule and the only one Orbit can fill in by itself.",
      "Click <span class='man-key'>Save</span>, then open the pool again and click <span class='man-key'>Pull from the till</span>. You should see something like <i>Card tips 240.00, service charge 310.00 over the period</i>, both filled in for you.",
      "Ask the staff what went into the jar and type it in <b>Cash tips declared</b>, for example 85.00. Nothing in any till knows this figure, so it has to be declared, and it should be their number rather than yours.",
      "Decide <b>Share the service charge</b>. Yes puts the 310.00 in the pool; no leaves it with the house. Whichever you pick, tell the staff: it is the question they ask first.",
      "Click <span class='man-key'>Split the pool</span>. With nobody listed, Orbit fills the list in from the hours actually clocked in the period and divides by them. You should see <i>635.00 split between 6 people (filled in from clocked hours)</i>.",
      "Look down the list. Change anybody's hours, add somebody who was missed, click <span class='man-key'>Save</span> and <span class='man-key'>Split the pool</span> again. The last rounding cent lands on the biggest share, so the split always comes to the pool exactly.",
      "Click <span class='man-key'>Pay it out</span>, choose <i>Handed over in cash</i> and the till or safe it comes out of, and save. The tips account is cleared, with one line per person so the ledger names who was paid what."
    ],
    fields: [
      ["From / To", "The period the tips were earned in. Pull from the till reads exactly this window.", "required"],
      ["Store", "One branch, or every store.", "optional"],
      ["Split", "By hours worked, by points, or evenly. Points are for a house that weights a chef above a runner; they are typed per person.", "required"],
      ["Card tips", "What the till took as a tip on a card or a transfer over the period. Pull from the till fills this in.", "auto"],
      ["Cash tips declared", "What went into the jar. Typed, because no till can know it.", "optional"],
      ["Service charge", "The service charge the till added to bills over the period. Pull from the till fills this in.", "auto"],
      ["Share the service charge", "Whether it goes into the pool or stays with the house.", "required"],
      ["Person / Hours / Points", "One row per person who worked the period. Hours drive the usual split, points the weighted one.", "optional"],
      ["Gets", "What that person's share comes to. Worked out by Split the pool, never typed.", "auto"]
    ],
    buttons: [
      ["Pull from the till", "Reads the card tips and the service charge the till actually took over the period and store."],
      ["Split the pool", "Works out each share. With an empty list it first fills in everybody who clocked hours in the period."],
      ["Pay it out", "Asks whether they are being handed cash or paid through the payroll, then posts it and clears the tips account."],
      ["Delete", "Only before it is paid out. It removes the split with it."]
    ],
    after: "<p>Nothing posts until <b>Pay it out</b>. Pulling and splitting only write figures onto the pool and its people, so a pool can be argued over and re-split as often as it takes.</p><p>Paying out posts one entry: <b>Tips owed to staff</b> down by the total, with a line naming each person and what they got, and the other side either the till or the safe it was paid from, or <b>salaries payable</b> when it goes through the payroll and out with the next run. The tips side of that account was credited when the shift was posted, so a company that pays out every pool ends each month with nothing owed, which is the figure worth checking.</p><p>Once paid, a pool is locked. It cannot be re-split or paid again.</p>",
    links: [
      { name: "Sessions", how: "Closing a shift posts its card tips to the tips account, which is what a pool later clears.", to: "pos.sessions" },
      { name: "Attendance", how: "The hours Split the pool fills the list in from.", to: "hr.att" },
      { name: "Employees", how: "Who can appear in a pool.", to: "hr.emp" },
      { name: "Payslip Runs", how: "Where tips go out when you pay them through the payroll instead of in cash.", to: "hr.runs" },
      { name: "Chart of Accounts", how: "4280 Tips owed to staff, created for every company.", to: "accounts" }
    ],
    mistakes: [
      ["There is nothing in this pool yet. Pull the takings, or declare the cash tips.", "Every figure is zero. Press Pull from the till, or type what was in the jar."],
      ["Nobody has hours clocked in this period. Add the people who worked it, with their hours, and split again.", "No attendance was recorded for the period, so there is nothing to divide by. Add the people by hand with their hours, then split."],
      ["This pool splits by hours and nobody has any. Enter the hours each person worked, or split evenly.", "The people are listed but their hours are empty. Fill them in, or change Split to Evenly."],
      ["This pool has already been paid out.", "A paid pool is history. Start a new one for the next period."],
      ["This company has no salaries payable account, so tips cannot go through payroll.", "Set it in Settings, Companies, Accounting accounts, or hand the tips over in cash."],
      ["The period ends before it starts", "From is later than To. Swap them."]
    ],
    tips: [
      "Run a pool for every period, even a quiet one. The tips account should come back to nothing; a balance that only grows means somebody has not been paid.",
      "Keep the <b>Note</b> field for the rule you actually used, in words. It is the first thing anybody asks about six months later.",
      "The declared cash figure is the staff's number. Writing your own in it is the fastest way to lose their trust in the whole arrangement."
    ]
  },

  "hr.avail": {
    title: "Availability",
    what: "What each person has told you about when they can and cannot work. A rule with a weekday repeats every week, so \"not Friday mornings\" is written once. A rule with a date is just that day. Every shift on the rota is checked against these, and anything that disagrees shows under <b>Watch out</b> on the Roster. It is a warning and never a refusal: a manager may know something the form does not.",
    when: [
      "Somebody joins and tells you the hours they are free.",
      "A student's term timetable changes.",
      "Somebody can work the next three Saturdays but not the fourth.",
      "The rota keeps being given out for a shift nobody turns up to, and you want to know why."
    ],
    how: [
      "Open <b>Employees &rsaquo; Attendances &rsaquo; Availability</b> and click <span class='man-key'>New</span>. In this example a barista cannot work Friday mornings because of a school run.",
      "Pick the person, set <b>Can they work then</b> to <i>No</i>, choose <b>Every</b> <i>Friday</i>, and put 06:00 in <b>From</b> and 12:00 in <b>To</b>.",
      "Type <i>School run</i> in <b>Why</b>. Write it: it is what a manager reads before asking them to come in anyway.",
      "Click <span class='man-key'>Save</span>. Now open <b>Roster</b> and put that person on a Friday 08:00 to 13:00 shift. The row shows <b>1 problem</b>, and opening it reads <i>Said they are not available on a Friday (06:00 to 12:00): School run</i>.",
      "To say when somebody <i>is</i> free rather than when they are not, add a rule with <b>Can they work then</b> on <i>Yes</i> and the hours. A shift outside every one of those hours then raises a softer note: <i>Rostered 13:00 to 23:00, but they are only free 14:00-22:00</i>.",
      "For a one-off, leave <b>Every</b> empty and put the day in <b>Or just this date</b>."
    ],
    fields: [
      ["Person", "Whose availability this is.", "required"],
      ["Can they work then", "No is the one that matters: it is what stops a shift being given out that nobody turns up for.", "required"],
      ["Every", "A weekday, for something that repeats. Leave it empty if you are giving a date.", "optional"],
      ["Or just this date", "One day only. Give this or a weekday, not both.", "optional"],
      ["From / To", "The hours the rule covers. Leave them empty and it covers the whole day.", "optional"],
      ["Why", "A sentence. It is the difference between a manager respecting the rule and overriding it blind.", "optional"]
    ],
    buttons: [
      ["New", "Adds a rule."],
      ["Filters", "<b>Cannot work</b> and <b>A single date</b>."],
      ["Group By", "<b>Person</b>, to read somebody's whole week at once."]
    ],
    after: "<p>Nothing is scheduled or changed by this screen. It is read by the Roster, which compares every shift against it and reports what disagrees. Orbit deliberately does not build a rota from availability: guessing who should work is a judgement about people, and a wrong guess that looks official is worse than no guess.</p>",
    links: [
      { name: "Roster", how: "Where the rules are checked. Anything that disagrees shows under Watch out.", to: "hr.roster" },
      { name: "Shift swaps", how: "What a person asks for when the rota has already gone out.", to: "hr.swaps" },
      { name: "Requests", how: "Approved leave is checked by the Roster too, from here rather than from availability.", to: "hr.leaves" },
      { name: "Employees", how: "Who can appear on this screen.", to: "hr.emp" }
    ],
    mistakes: [
      ["Both a weekday and a date are filled in", "The date wins and the weekday is ignored. Clear one of them so the rule reads the way you meant it."],
      ["The rota shows no warning for a rule I added", "Check the hours. A rule from 06:00 to 12:00 only clashes with a shift that actually runs in those hours."],
      ["I said somebody is free 14:00 to 22:00 and the rota complains anyway", "A shift that starts before 14:00 or ends after 22:00 is outside the hours they gave. That is the softer note, not a problem: publish it if they have agreed."],
      ["Person is required", "Pick who the rule is about."]
    ],
    tips: [
      "Ask for availability once, at the start, and keep it here rather than in a phone. It is the single most common cause of a shift nobody covers.",
      "A rule with no hours covers the whole day, which is the right way to record \"never Sundays\".",
      "Delete a rule when somebody's life changes rather than adding a contradicting one: the rota reads them all."
    ]
  },

  "hr.swaps": {
    title: "Shift swaps",
    what: "Somebody asking to give up a shift, or to swap one. A request starts on the rota: open the shift and press <span class='man-key'>Hand it over</span>. It sits here until somebody decides it, and approving it moves the shift onto whoever is taking it, which is the only thing a request like this is for.",
    when: [
      "A person cannot work a shift that has already been published.",
      "Two people have agreed to swap and want it recorded rather than remembered.",
      "You are going through the week's requests before the rota goes out.",
      "You want to see who keeps giving shifts away."
    ],
    how: [
      "A request is made from the rota, not here. Open <b>Employees &rsaquo; Attendances &rsaquo; Roster</b>, open the shift, and click <span class='man-key'>Hand it over</span>.",
      "Choose <i>Give it away to anyone who will take it</i> or <i>Swap it with somebody</i>, pick the person if one has already agreed, type the reason and save. You should see <i>Asked. It is waiting in Shift swaps.</i>",
      "Open <b>Shift swaps</b>. The request shows the shift, who is giving it up, who is taking it (or <i>nobody yet</i>) and why.",
      "Open it. If nobody has taken it, pick somebody in <b>Taken by</b> once they agree.",
      "Before approving, look at the rota for that person: if they are on leave or have said they cannot work it, the rota will already be saying so.",
      "Click <span class='man-key'>Approve</span>. You should see <i>Approved. Rita works 2026-10-16 now.</i> and the rota row changes to them, with a note recording who it came from.",
      "Click <span class='man-key'>Decline</span> instead and the rota is left exactly as it was, with the reason kept on the request."
    ],
    fields: [
      ["Shift", "The date and hours being handed over. Not editable: change the shift on the rota instead.", "auto"],
      ["Given up by", "Whoever asked.", "auto"],
      ["Taken by", "Who will work it. A request can be approved only once this is filled in, because approving means moving the shift onto somebody.", "optional"],
      ["Why", "The reason, as given. Worth keeping.", "optional"],
      ["Status", "Requested until decided, then Approved or Declined. A decided request is never decided again.", "auto"]
    ],
    buttons: [
      ["Approve", "Moves the shift to the person taking it and notes where it came from."],
      ["Decline", "Says no. The rota is untouched."],
      ["Save", "Records a taker or an edited reason without deciding anything."]
    ],
    after: "<p>Approving changes the rota row itself: the employee becomes the person taking it, and the shift's note records who handed it over, so the history is on the shift rather than only on the request. Declining changes nothing at all.</p><p>A decided request is locked. If a swap needs undoing, change the rota directly: a second swap request pretending to reverse the first would leave two half-truths in the record.</p>",
    links: [
      { name: "Roster", how: "Where requests start, and what approving one changes.", to: "hr.roster" },
      { name: "Availability", how: "Worth checking before approving: it is what the rota warns against.", to: "hr.avail" },
      { name: "Employees", how: "Who can give up or take a shift.", to: "hr.emp" }
    ],
    mistakes: [
      ["Nobody has taken this shift yet, so there is nothing to approve. Find a taker first, or decline it.", "A giveaway with no taker cannot be approved: the shift has to go to somebody. Fill in Taken by, or decline it and change the rota yourself."],
      ["That shift is already theirs.", "The person taking it is the one already on the shift. Pick somebody else."],
      ["That request has already been decided (approved).", "It is history. Change the rota directly if something needs undoing."],
      ["The person taking the shift does not work for this company.", "They were removed since the request was made. Pick somebody current."],
      ["The shift this is about no longer exists.", "Somebody took it off the rota. Decline the request and rebuild the shift."]
    ],
    tips: [
      "Group by <b>Status</b> and filter to <b>Waiting on a decision</b> for the only list that matters on a Monday morning.",
      "A giveaway with no taker is a shift up for grabs. Leaving it here, visible, is better than a message nobody reads.",
      "Approve rather than editing the rota by hand even when you know who is covering: the note on the shift is what settles an argument later."
    ]
  }

});
