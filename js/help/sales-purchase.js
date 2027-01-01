/* Orbit screen help: Sales, Purchase, CRM and Estimation.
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
 * <span class='man-key'>Save draft</span> for a button name.
 */
orbitScreenHelp({

  "so.list": {
    title: "Quotations",
    what: "A <b>quotation</b> is a price offer you give a customer before they say yes. Once they accept, you <b>Confirm</b> it and it becomes a <b>sales order</b>, and from the order you create the invoice. The list shows every quotation and sales order for the company; opening one shows the document itself. A quotation changes nothing in your accounts.<br><br>A quote is not only a price list: <b>+ Section</b> adds a heading that groups the lines under it, and <b>+ Note</b> adds free text under a line, for the scope in words, an exclusion or a condition. Neither carries a quantity or a price, neither counts towards any total, and both keep their place and print with the document.",
    when: [
      "A customer asks what something would cost, and you want to send a priced offer.",
      "A customer has accepted a price and you want to record the deal as a sales order.",
      "A confirmed order is ready to bill, and you want the invoice built from the same lines.",
      "You want to find an old offer, or see which quotations never turned into orders."
    ],
    how: [
      "Open <b>Sales &rsaquo; Orders &rsaquo; Quotations</b> and click <span class='man-key'>New</span>. For this example, an office supplies wholesaler is quoting a hotel 40 desk chairs at 85.00 each plus 11% VAT.",
      "Pick the <b>Customer</b>. If the hotel is not in the list, choose <i>+ Add a new customer...</i> at the bottom of the list, type the name and click <span class='man-key'>Create &amp; select</span>.",
      "Check the <b>Order Date</b>, and type the customer's reference in <b>Reference / Note</b> if they gave one, for example <i>Enquiry 118</i>.",
      "On the first line, search for the chair in <b>Product</b>. You should see the description, the unit, the price and the sales tax fill in from the product.",
      "Type 40 in <b>Qty</b> and check the <b>Price</b> is 85.00 and <b>Tax</b> is the 11% VAT. The line's Subtotal shows 3,400.00.",
      "Check the totals under the lines: Untaxed Amount 3,400.00, Taxes 374.00, Total 3,774.00.",
      "Click <span class='man-key'>Save</span>. You should see a number such as <i>SO/2026/0007</i> and the stage still on <b>Quotation</b>. Click <span class='man-key'>Print</span> to send the customer a copy.",
      "When the hotel accepts, open the quotation and click <span class='man-key'>Confirm</span>. The stage moves to <b>Sales Order</b> and the lines become read-only.",
      "When you are ready to bill, click <span class='man-key'>Create Invoice</span>. Orbit opens a draft invoice with the same lines; check it and post it from there."
    ],
    fields: [
      ["Customer", "Who the offer is for. Only contacts marked as a customer appear. <i>+ Add a new customer...</i> creates one without leaving the form. The list has no empty choice, so check it shows the right name before saving. If the customer has a pricelist on their contact card, it prices the lines you add.", "required"],
      ["Project", "The job this sale belongs to, if any, listed as its code and name. It is copied onto the invoice you create from the order. <span class='man-key'>+ New</span> opens a small <b>New project</b> box with the project's name and its code, so you can start one on the spot.", "optional"],
      ["Currency", "Always the company currency on this screen. It cannot be changed here.", "auto"],
      ["Order Date", "The date of the offer or the order. It starts as today.", "auto"],
      ["Valid until", "The last day the customer can accept these prices. A quotation made from a template takes the template's own validity, for example 14 days from today. It prints on the quotation, and once the date has passed an <i>Expired</i> badge shows beside it until the order is confirmed.", "optional"],
      ["Reference / Note", "A short reference, for example the customer's enquiry number. It prints under Reference. The long text, the scope and the conditions, belongs in Terms and notes.", "optional"],
      ["Terms and notes (the second tab)", "Everything the customer reads under the prices: the scope, what is excluded, the payment milestones, how long the offer stands. It can be pages long, and it is formatted text, so the box shows it the way it will print. The small toolbar above the box does <b>B</b> bold, <b>I</b> italic, <b>U</b> underline, <b>H1</b> and <b>H2</b> headings, bulleted and numbered lists, and the two arrows move a sub-clause such as <i>a.</i> one step in or out (<span class='man-key'>Tab</span> and <span class='man-key'>Shift+Tab</span> do the same). <span class='man-key'>Table</span> draws a payment schedule: drag across the grid for the size you want, then <span class='man-key'>Tab</span> walks the cells and adds a row at the end. Pasting from Word, a mail or another system keeps the headings and the table and leaves that program's styling behind. It prints at the end of the document and goes out with the emailed copy. A quotation made from a template starts with the template's terms, so this is the copy for this one customer: changing it here never changes the template.", "optional"],
      ["Product (on a line)", "Type part of a name or code to search your products. Picking one fills the description, the unit, the Sales price and the sales tax. When the customer has a pricelist, the price is then replaced by the pricelist price.", "optional"],
      ["Description (on a line)", "What the line is for, as the customer will read it. A line with no description and no amount is ignored when you save.", "optional"],
      ["Qty (on a line)", "How many. It starts at 1.", "required"],
      ["Unit (on a line)", "The unit of measure, filled from the product. <i>+ Add a unit...</i> creates a new one.", "optional"],
      ["Price (on a line)", "The price of one, before tax.", "required"],
      ["Size, material, glass and colour (on a line)", "Shown under the description when the product is sold in sizes or colours. Your choice writes the description and sets the price of that size. A customer's own price list still applies. You can change the description and the price by hand afterwards.", "optional"],
      ["Disc % (on a line)", "A percentage off this one line, for example 40 for forty percent off. The line Subtotal is Qty times Price less the discount, so leaving it at 0 charges the full price. The document total follows it, and it prints as a <b>Disc %</b> column, but only when some line on the document actually has a discount.", "optional"],
      ["Tax (on a line)", "The tax added to the line, from your list of taxes. Choose No tax for none.", "optional"],
      ["Pos (on a line)", "The line's position number, 1, 2, 3 and so on. It renumbers itself when you add or remove lines.", "auto"],
      ["Untaxed Amount, Taxes, Total", "Worked out from the lines as you type.", "auto"],
      ["Ordered, Invoiced, Paid, Outstanding (the strip under the title)", "Shown once the quotation is confirmed, read from the invoices raised against it: what was ordered, what has been invoiced and paid, and what the customer still owes, in red while anything is left. Badges beside them say <i>Not invoiced</i>, <i>Partly invoiced</i> or <i>Invoiced</i>, and <i>Unpaid</i>, <i>Partly paid</i> or <i>Paid</i>. A credit note counts backwards and a draft invoice is left out, with a note saying so.", "auto"],
      ["Photos &amp; documents", "The customer's own paperwork, kept on the quotation: their purchase order, your quotation with their signature on it, a photograph of a signed page. It stays there after the quotation is confirmed, since the signed copy usually comes later. Files are private to your company.", "optional"]
    ],
    buttons: [
      ["New", "Starts a blank quotation."],
      ["Save", "Saves the quotation. It gets its number the first time and stays a quotation you can change."],
      ["Confirm", "Saves the quotation and turns it into a sales order. If an approval rule covers sales orders of this amount, it goes to the approver first and stays a quotation; once approved, click Confirm again."],
      ["Discard", "Goes back to the list without saving what you changed."],
      ["+ Add a line", "Adds an empty line. The &times; at the end of a line removes it. Quicker: <b>Enter</b> moves along a line box by box, and on the last box of the last line it adds the next line and drops the cursor straight into <b>Product</b>."],
      ["+ Section", "Adds a heading row that groups the lines under it, for example Curtain wall. It carries no quantity or price, is left out of every total, and prints in bold on the document."],
      ["+ Note", "Adds a line of free text under the line above: the scope in words, an exclusion, a condition. No quantity, no price, no part in any total, and it prints with the document."],
      ["Create Invoice", "Shown on a confirmed sales order. Creates a draft customer invoice dated today, due in 30 days, with the order's lines, tax and project, and opens it."],
      ["Edit", "Shown on a confirmed sales order to people who can manage Sales. Opens its lines and details for changes: prices, quantities, new lines. A line already invoiced cannot go below the invoiced quantity, change product or be removed, and invoices already made are not changed. A higher total goes through the approval rules first. <b>Save changes</b> keeps the order confirmed, and the version before is kept under <i>Edited after confirming</i>; <b>Cancel</b> leaves it as it was."],
      ["&#171; &#8249; &#8250; &#187;", "Four buttons beside the title when you opened the document from the list. Step to the first, previous, next or last one in the list's order without going back to it. Alt with the left or right arrow key steps one at a time, Alt+Home and Alt+End jump to the two ends, and <i>3 of 40</i> shows where you are."],
      ["Print", "Prints the document, or saves it as a PDF from the print window."],
      ["Print with pictures", "Prints the same lines and the same totals as an A4 landscape offer with a picture of each product. In the print window choose Save as PDF to get a file you can send. Each picture is, in this order: a picture you added to this order and named <i>Line 1</i>, <i>Line 2</i> and so on; the website's photo of the exact size, material and colour; the picture uploaded on the product; the product's <i>Photo</i> link. Lines with no picture print in a table. Give a line the quantity 0 and a price to show it as an <b>option</b>, outside the total; one product with one or two options of itself prints as a page to choose from. The usual terms and the deposit come from Company Profile, Document design."],
      ["Invoices", "The counter at the top of an order that has been invoiced. Opens the first invoice made from it."],
      ["Select, Export, Filters, Group By, Columns", "On the list: Filters show only Quotations or only Sales Orders, Group By gathers them by customer or status, Columns picks what shows, Export downloads the list as a CSV file."]
    ],
    after: "A quotation and a sales order change nothing in your accounts or your stock. The money only moves when you post the invoice made from the order: the customer then owes you and the sale counts in your reports. The invoice carries the order's project, so it counts in that project's figures once posted.",
    links: [
      { name: "Invoices", how: "Create Invoice on a sales order opens a draft invoice here with the same lines.", to: "inv.out" },
      { name: "Customers", how: "Every quotation belongs to a customer; their pricelist is set on their contact card.", to: "cust" },
      { name: "Products", how: "Picking a product fills the description, unit, price and sales tax.", to: "products" },
      { name: "Pricelists", how: "A customer's pricelist replaces the product price on the lines you add.", to: "sale.pricelists" },
      { name: "Quotation Templates", how: "Create quotation on a template starts a quotation with its lines already filled in.", to: "sale.qtempl" },
      { name: "Leads", how: "Create Quotation on a lead starts a draft quotation for that lead's customer.", to: "crm.leads" },
      { name: "Approval Rules", how: "A rule for sales orders above an amount makes Confirm wait for the approver.", to: "approvals.rules" },
      { name: "Tenders", how: "For a priced bid with a cost breakdown and margin, use a tender instead.", to: "est.list" }
    ],
    mistakes: [
      ["Pick a customer", "There is no customer to choose. Add one with <i>+ Add a new customer...</i> or in Customers."],
      ["Add at least one line", "Every line is empty. Give at least one line a description or an amount."],
      ["Sent for approval (amount)", "Not an error: an approval rule covers sales orders of this amount. It stays a quotation until the approver decides; then click Confirm again."],
      ["Already awaiting approval", "You clicked Confirm again before the approver decided. Wait for the decision in Approvals."],
      ["Someone else changed this quotation while you had it open. Your changes were not saved - reload the page to get the latest version, then re-enter them.", "Another person saved the same quotation after you opened it. Reload, then make your change again."],
      ["The price is not the one on the customer's pricelist", "The pricelist price is only applied when you pick the product on a line. Pick the customer first, then add the lines; changing the customer afterwards does not reprice lines already there."],
      ["Two invoices for the same order", "Create Invoice stays on a sales order after you use it, and each click makes another draft invoice. Check the Invoices counter at the top before clicking, and delete a duplicate draft from Invoices."]
    ],
    tips: [
      "Save a quotation before you print it so the printout carries its number.",
      "The Quotations filter on the list is the quickest way to see offers that were never confirmed.",
      "A quotation made from a template or a lead starts with the first customer in the list selected when none was set. Check the Customer before you save."
    ]
  },

  "sale.pricelists": {
    title: "Pricelists",
    what: "A <b>pricelist</b> is a set of special prices for the customers you give it to: a fixed price for an item, or a percentage off its normal Sales price. You create the pricelist here, then choose it on a customer's contact card. From then on, when you add a product to a quotation for that customer, Orbit uses the pricelist price.",
    when: [
      "A trade customer or a reseller gets a discount on some or all of your products.",
      "You have agreed a fixed price for an item with one or more customers.",
      "A pricelist is out of date and needs new rates, or should be archived."
    ],
    how: [
      "Open <b>Sales &rsaquo; Configuration &rsaquo; Pricelists</b> and click <span class='man-key'>New</span>. For this example, a coffee roaster gives cafe customers 10% off everything and a fixed 18.00 on its 1 kg house blend.",
      "Type the name at the top, for example <i>Cafe trade prices</i>. Leave <b>Currency</b> as your company currency and <b>Active</b> on Active.",
      "On the first rule, leave <b>Product</b> on <i>(any product)</i>, leave <b>Fixed price</b> empty and type 10 in <b>% off</b>.",
      "Click <span class='man-key'>+ Add rule</span>. Pick the house blend in <b>Product</b> and type 18.00 in <b>Fixed price</b>.",
      "Click <span class='man-key'>Save</span>. You should see <i>Saved</i> and the two rules still there.",
      "Open the cafe's contact card in Customers, choose <i>Cafe trade prices</i> as its pricelist and save.",
      "Start a quotation for that cafe and add the house blend. You should see the price change to 18.00. Add any other product and you should see its Sales price less 10%."
    ],
    fields: [
      ["Pricelist name", "What you call the pricelist, so you can pick it on a contact card. Left blank, it saves as <i>Pricelist</i>.", "optional"],
      ["Currency", "A label for the currency the prices are in. It starts as your company currency. Orbit does not convert prices with it.", "optional"],
      ["Active", "Active pricelists can be chosen on a contact card. Archived ones are hidden from that choice.", "optional"],
      ["Product (on a rule)", "The item the rule is for, or <i>(any product)</i> for a rule that applies to every item that has no rule of its own.", "optional"],
      ["Min qty (on a rule)", "A minimum quantity for the rule, stored with it. It starts at 1. The quotation does not compare it with the quantity ordered: when a product has several rules, the one with the highest Min qty is used.", "optional"],
      ["Fixed price (on a rule)", "The exact price to charge. When it is filled in, it wins over % off.", "optional"],
      ["% off (on a rule)", "A discount taken off the product's Sales price, for example 10 for ten percent. Used when Fixed price is empty.", "optional"]
    ],
    buttons: [
      ["New", "Starts a blank pricelist."],
      ["Save", "Saves the name, currency, status and all the rules. A rule with no product, no fixed price and no discount is dropped."],
      ["Discard", "Goes back to the list without saving."],
      ["+ Add rule", "Adds an empty rule. The &times; at the end of a rule removes it."],
      ["Delete", "On a saved pricelist. Removes it for good after you confirm. A pricelist still chosen on a contact cannot be deleted; archive it instead."],
      ["Select", "On the list: tick pricelists, then Archive or Delete them together."]
    ],
    after: "A pricelist changes nothing in your accounts. It only changes the starting price on quotation lines for customers who have it on their contact card, and only at the moment you pick a product on a line. Quotations and invoices already made keep their prices.",
    links: [
      { name: "Customers", how: "Choose the pricelist on the customer's contact card; without that it is never used.", to: "cust" },
      { name: "Quotations", how: "Picking a product on a quotation line for that customer applies the pricelist price.", to: "so.list" },
      { name: "Products", how: "A % off rule is taken from the product's Sales price.", to: "products" }
    ],
    mistakes: [
      ["Save failed", "Saving changes to an existing pricelist did not work, often because your role cannot manage Sales. Reload and try again, or ask an owner to check your role."],
      ["This pricelist is used in other records - it can't be deleted. Archive it instead.", "A contact still has this pricelist. Set Active to Archived instead, or take it off the contact first."],
      ["The pricelist price does not appear on a quotation", "The customer does not have this pricelist on their contact card, or the product was added before the customer was picked. Set the pricelist on the contact, then pick the product again on the line."],
      ["Every product gets the same fixed price", "An <i>(any product)</i> rule has a Fixed price. Use % off on the any-product rule, and fixed prices only on rules for a named product."]
    ],
    tips: [
      "Keep one any-product rule for the general discount and add named-product rules only for the exceptions.",
      "Changing a pricelist does not reprice quotations already saved. Pick the product again on a line to pick up the new price."
    ]
  },

  "sale.qtempl": {
    title: "Quotation Templates",
    what: "A <b>quotation template</b> is a ready-made set of lines you quote again and again, such as a standard package or a set menu. You build it once here, and <span class='man-key'>Create quotation</span> turns it into a new draft quotation with the lines filled in, so you only pick the customer and adjust.",
    when: [
      "You send the same kind of offer many times, with the same items and prices.",
      "You want new staff to start quotes from an agreed list rather than a blank page.",
      "A standard package has changed and its lines or prices need updating."
    ],
    how: [
      "Open <b>Sales &rsaquo; Configuration &rsaquo; Quotation Templates</b> and click <span class='man-key'>New</span>. For this example, an events caterer sets up its standard buffet for 50 guests.",
      "Type the name at the top, for example <i>Buffet for 50</i>, and set <b>Validity</b> to 14 so every quotation from it stands for a fortnight.",
      "In <b>Terms and notes</b>, write what the customer reads under the prices: what is included, what is not, the payment milestones. Make each clause heading an <b>H1</b> and put the milestones in a <span class='man-key'>Table</span> with a column for the stage, the percentage and the amount, because the schedule is the part a customer reads twice. This is the master copy, so it is worth writing once and properly. Every quotation made from this template starts with this text and prints it at the end.",
      "On the first line, pick <i>Buffet menu per guest</i> in <b>Product</b>. You should see the description and the unit price fill in from the product. Set <b>Qty</b> to 50.",
      "Add a line for a service with no product: leave Product on <i>(free text)</i>, type <i>Waiting staff, 4 hours</i> in <b>Description</b>, 1 in Qty and 240.00 in <b>Unit price</b>.",
      "Click <span class='man-key'>Save</span>. You should see <i>Saved</i>.",
      "When a customer asks for the buffet, open the template and click <span class='man-key'>Create quotation</span>. You should see <i>Quotation created</i> and a new draft quotation open with both lines.",
      "On the quotation, pick the <b>Customer</b>, set the tax on each line and change the quantities if needed, then click <span class='man-key'>Save</span>."
    ],
    fields: [
      ["Template name", "What you call the template. Left blank, it saves as <i>Template</i>.", "optional"],
      ["Validity", "How many days a quotation made from this template stays open. Create quotation turns it into the quotation's <b>Valid until</b> date, counted from the day you make it. Left empty, the quotation has no end date.", "optional"],
      ["Terms and notes", "The scope, the exclusions and the payment terms, as long as they need to be, as formatted text: headings, lists, an indented sub-clause and a payment schedule as a real table. Create quotation copies all of it onto the quotation itself, where it can be edited for that one customer, and it prints at the end of the document. The quotation's own <b>Reference</b> is set to <i>From template:</i> and the template name, so you can see where it came from.", "optional"],
      ["Product (on a line)", "An item from your products, or <i>(free text)</i> for a line with only a description. Picking a product fills the description and unit price from it, on every line, including lines added with + Add line. A description or price you typed yourself is kept; one that came from the product picked before changes to the new product's.", "optional"],
      ["Description (on a line)", "What the line is for. A line with no description and no product is dropped when you save.", "optional"],
      ["Qty (on a line)", "How many. It starts at 1.", "optional"],
      ["Unit price (on a line)", "The price of one, before tax.", "optional"]
    ],
    buttons: [
      ["New", "Starts a blank template."],
      ["Save", "Saves the template and its lines."],
      ["Discard", "Goes back to the list without saving."],
      ["+ Add line", "Adds an empty line. The &times; at the end of a line removes it."],
      ["Create quotation", "On a saved template. Saves it, then creates a draft quotation dated today, with the template's lines, prices and note and no tax, and opens it."],
      ["Delete", "On a saved template. Removes it for good after you confirm. Quotations already made from it are not touched."]
    ],
    after: "A template changes nothing in your accounts. Create quotation makes a new draft quotation in Sales; that too changes nothing until an invoice made from the confirmed order is posted.",
    links: [
      { name: "Quotations", how: "Create quotation opens the new draft quotation there.", to: "so.list" },
      { name: "Products", how: "A product picked on a template line fills the description and price.", to: "products" }
    ],
    mistakes: [
      ["Save failed", "Saving changes to an existing template did not work, often because your role cannot manage Sales. Reload and try again."],
      ["The quotation has no tax", "Template lines carry no tax. Set the Tax on each line of the quotation before you save it."],
      ["The quotation shows the wrong customer", "The quotation starts without a customer, and the list then shows the first name. Pick the right customer before you save."]
    ],
    tips: [
      "Keep prices on templates up to date: the quotation copies the template price, not the product's current price.",
      "Use free text lines for labour or services you do not keep as products."
    ]
  },

  "po.list": {
    title: "Purchase Orders",
    what: "A <b>purchase order</b> (PO) is the order you place with a supplier: what you are buying, how many and at what price. While it is a draft it is a request for a quotation; <span class='man-key'>Confirm</span> makes it a purchase order. From a confirmed order you <b>receive the goods</b>, which puts stock items into inventory, and <b>create the bill</b>, so nothing is typed twice. The order itself posts nothing to your accounts.",
    when: [
      "You are ordering goods or a service from a supplier.",
      "Goods on an order have arrived and need receiving into stock.",
      "The supplier's invoice has come in and you want the bill built from the order.",
      "You want to see what has been ordered, received and billed on each line."
    ],
    how: [
      "Open <b>Purchase &rsaquo; Orders &rsaquo; Purchase Orders</b> and click <span class='man-key'>New</span>. For this example, an electronics retailer orders 30 phone chargers at 6.50 each plus 11% VAT.",
      "Pick the <b>Vendor</b>. If the supplier is new, choose <i>+ Add a new supplier...</i>, type the name and click <span class='man-key'>Create &amp; select</span>.",
      "On the first line, search for the charger in <b>Product</b>. You should see the description, unit, cost price and purchase tax fill in.",
      "Type 30 in <b>Qty</b>, check <b>Price</b> 6.50, <b>Basis</b> each and <b>Destination</b> Warehouse. The totals show Untaxed Amount 195.00, Taxes 21.45, Total 216.45.",
      "Click <span class='man-key'>Confirm</span>. You should see <i>Purchase order confirmed</i>, a number such as <i>PO/2026/0012</i>, and the stage on <b>Purchase Order</b>. The lines now show Ordered, Received and Billed columns.",
      "When the delivery arrives, click <span class='man-key'>Receive goods</span>. The <b>Goods Receipt</b> page opens with the 30 chargers still to receive.",
      "Pick who checked it in under <b>Received by</b>, change <b>Qty received</b> if only part came, and click <span class='man-key'>Confirm receipt</span>. You should see <i>Receipt saved - 1 item(s) added to inventory</i> and 30 in the Received column.",
      "When the supplier's invoice arrives, click <span class='man-key'>Create Bill</span>. You should see <i>Bill created (draft)</i> and the draft bill open with the same line and total.",
      "Check the bill against the supplier's paper, then <span class='man-key'>Confirm &amp; post</span> it. Back on the order, you should see <i>Received &amp; billed &middot; closed</i>, and the strip under the title showing <b>Billed 216.45</b>, <b>Paid 0.00</b>, <b>Outstanding 216.45</b> with an <i>Unpaid</i> badge.",
      "Pay the supplier, from the bill with <span class='man-key'>Register Payment</span> or from the cash desk. Come back to the order: the strip now reads <b>Paid 216.45</b>, <b>Outstanding 0.00</b>, the badge says <i>Paid</i> and the stage bar lights <b>Paid</b>. Nobody has to open the bill to answer whether the order was settled.",
      "Keep the supplier's own quotation with the order. Scroll to <b>Photos &amp; documents</b>, click <span class='man-key'>Add</span> and pick the PDF they emailed. You should see a <b>PDF</b> tile with the file name under it, and clicking the tile opens the file. The 216.45 on this order can now be read against the paper it came from, by anybody, without hunting through somebody's mail."
    ],
    fields: [
      ["Vendor", "The supplier you are ordering from. Only contacts marked as a vendor appear. The list has no empty choice, so an order started from a take-off or a blanket shows the first supplier until you change it.", "required"],
      ["Project", "The job the purchase is for, so the order counts as committed cost for that project. It is listed as its code and name, for example <i>BTW · Beirut Tower</i>, but the printed order shows only the code, so the supplier can follow up by code without seeing the project's real name. <span class='man-key'>+ New</span> opens a <b>New project</b> box for its name and code, suggested from the name. The project is copied onto the bill.", "optional"],
      ["Cost Code", "The budget bucket for job costing, such as materials or subcontract. It is set for the whole order. Leave it empty to let each line follow its product, or use <b>Cost parts</b> on the confirmed order to choose line by line.", "optional"],
      ["Currency", "Always the company currency on this screen.", "auto"],
      ["Order Date", "The date the order is placed. It starts as today.", "auto"],
      ["Expected delivery", "The date the supplier promised the goods. Vendor Scorecards count an order as on time when it is fully received by this date, and as late while it is still open after it. On a blanket agreement (a BPO number) the same field is called <b>Valid until</b>.", "optional"],
      ["Reference / Note", "Any note on the order, for example the supplier's quote number. Orders made by other screens put their source here, such as <i>Awarded from RFQ/2026/0003</i> or <i>Release of BPO/2026/0001</i>.", "optional"],
      ["Product (on a line)", "Search your products by name or code. Picking one fills the description, unit, cost price and purchase tax, and shows the size boxes that fit the material.", "optional"],
      ["Description (on a line)", "What the line is for. A line with no product is a cost line: it can be billed but only received with Destination set to Site.", "optional"],
      ["Size W, Size H, L / Thk (on a line)", "Only for products set up as a sheet or a bar. For a sheet, the width and height in millimetres and the thickness; for a bar, the length in metres. Area shows the sheet area. A dash means the product needs no size.", "optional"],
      ["Qty (on a line)", "How many items, sheets or bars.", "required"],
      ["Unit (on a line)", "The unit of measure, filled from the product. <i>+ Add a unit...</i> creates a new one.", "optional"],
      ["Price (on a line)", "The price in the unit chosen in Basis, before tax.", "required"],
      ["Disc % (on a line)", "A percentage off this one line, for example 40 for forty percent off. The line Subtotal is Qty times Price less the discount, so leaving it at 0 charges the full price. The document total follows it, and it prints as a <b>Disc %</b> column, but only when some line on the document actually has a discount.", "optional"],
      ["Basis (on a line)", "What the Price is per: each, or for materials per sheet, per m2, per kg, per bar, per metre, per container, per litre, per roll or per linear m. Orbit turns it into a price per item using the size, and the Subtotal uses that.", "optional"],
      ["Destination (on a line)", "Where the goods go when received. <b>Warehouse</b> puts them into stock, <b>Factory</b> into the factory location, <b>Site</b> straight to the job as a cost without entering stock.", "optional"],
      ["Tax (on a line)", "The purchase tax on the line.", "optional"],
      ["Terms and notes (the second tab)", "Anything the supplier should read with the order: site access, delivery conditions, what counts as complete. It is formatted text with the same toolbar as a quotation, and it prints at the end of the order.", "optional"],
      ["Untaxed Amount, Taxes, Total", "Worked out from the lines.", "auto"],
      ["Ordered, Billed, Paid, Outstanding (the strip under the title)", "Read from the bills raised against this order, so the order answers for itself. <b>Ordered</b> is the order total; <b>Billed</b> is what the posted bills come to; <b>Paid</b> is what has been settled on them; <b>Outstanding</b> is what is still owed, in red while anything is left. A vendor credit note counts backwards, and a bill still in draft is left out with a note saying so. Beside them, badges say whether the goods are <i>Not received</i>, <i>Partly received</i> or <i>Received</i>, whether the order is <i>Not billed</i>, <i>Partly billed</i> or <i>Billed</i>, and whether it is <i>Unpaid</i>, <i>Partly paid</i> or <i>Paid</i>. Once everything is received, billed and settled it also says <i>Closed</i>. The stage bar at the top follows the same story: RFQ, Purchase Order, Received, Billed, Paid.", "auto"],
      ["Photos &amp; documents", "The paper the order came from, kept on the order. <span class='man-key'>Add</span> takes the supplier's quotation as a PDF, a photograph of a price written by hand, the copy they countersigned. It stays there after the order is confirmed, because the signed copy usually arrives later. Three quotes for one job are three draft orders, each with its own file, so every figure on a line can be read against the document it came from. Files are private to your company and come down with the backup.", "optional"]
    ],
    buttons: [
      ["New", "Starts a blank order."],
      ["Save", "Saves the order as a draft you can still change. It gets its number the first time."],
      ["Confirm", "Saves and confirms the order. If an approval rule covers purchase orders of this amount, it goes to the approver first and stays a draft; once approved, click Confirm again."],
      ["Discard", "Goes back to the list without saving."],
      ["+ Add a line", "Adds an empty line. The &times; removes a line. Quicker: <b>Enter</b> moves along a line box by box, and on the last box of the last line it adds the next line and drops the cursor straight into <b>Product</b>."],
      ["+ Section", "Adds a heading row that groups the lines under it, for example Curtain wall. It carries no quantity or price, is left out of every total, and prints in bold on the document."],
      ["+ Note", "Adds a line of free text under the line above: the scope in words, an exclusion, a condition. No quantity, no price, no part in any total, and it prints with the document."],
      ["+size", "Adds another line for the same item right below, so you can order a second size of it."],
      ["Receive goods", "On a confirmed order not yet fully received. Opens the Goods Receipt page with every line that still has something to receive."],
      ["Create Bill", "On a confirmed order not yet fully billed. Creates a draft vendor bill dated today, due in 30 days, and opens it. A stocked product line is billed for what was received and not billed yet; a service or description line for what was ordered and not billed yet. Each line's Billed quantity goes up by what the bill took. When goods are still to arrive you see <i>Bill created (draft) for what was received and not billed yet</i>, and Create Bill stays on the order for the rest."],
      ["Cost parts", "On a confirmed order, when the company has cost codes. Shows what each line is counted under when the project is compared with its budget or estimate, and lets you change it. No amount changes, and bills made later from the order keep the choice."],
      ["Edit", "Shown on a confirmed order to people who can manage Purchase. Opens its lines and details for changes. A line already received or billed cannot go below that quantity, change product or be removed, and receipts and bills already made are not changed. A higher total goes through the approval rules first. <b>Save changes</b> keeps the order confirmed with its received and billed quantities, and the version before is kept under <i>Edited after confirming</i>; <b>Cancel</b> leaves it as it was."],
      ["Receipts", "The counter at the top of an order that has been received. Opens its receipt, or lets you pick one when there are several. A receipt with the wrong quantity is corrected there, with Edit."],
      ["&#171; &#8249; &#8250; &#187;", "Four buttons beside the title when you opened the order from the list. Step to the first, previous, next or last order in the list's order without going back to it. Alt with the left or right arrow key steps one at a time, Alt+Home and Alt+End jump to the two ends, and <i>3 of 40</i> shows where you are."],
      ["Print", "Prints the order for the supplier, or saves it as a PDF. Each row names its item (the product, with the line's description, such as a position mark, under it), with sizes and areas. When the order has a project, only the project's code is printed, never its name."],
      ["Bills", "The counter at the top of an order that has a bill. Opens the first bill made from it."],
      ["Confirm receipt (Goods Receipt page)", "Records what arrived, moves stock items into inventory and adds to each line's Received quantity."],
      ["+ Add a product and Scan barcode (Goods Receipt page)", "Add an extra line, typed or read from a barcode or QR label with the device camera."],
      ["Add (Photos &amp; documents)", "Chooses a file or a photograph to keep on the order. Images are shrunk automatically; a PDF is kept exactly as it is. On a brand new order the file is held until you press Save and uploaded then. Click a tile to open the file, and the &times; on it to remove it."]
    ],
    after: "Confirming posts nothing, but a confirmed order counts as committed cost for its project. Receiving a stock item (a product kept in stock or consumed) with Destination Warehouse or Factory creates a stock move and posts its value at the order price: debit your stock account, credit the goods received account. Receiving a Site line, or a service, only updates the Received quantity. The bill made with Create Bill sends stock lines to the goods received account, clearing it, and other lines to the product's expense account; it counts in what you owe once posted. The 3-Way Match screen compares all three.",
    links: [
      { name: "Bills", how: "Create Bill opens a draft bill with the order's lines; post it from there.", to: "inv.in" },
      { name: "3-Way Match", how: "Compares each line's ordered, received and billed quantity and price.", to: "pur.match" },
      { name: "Vendors", how: "Every order belongs to a vendor.", to: "vend" },
      { name: "RFQ / Compare Quotes", how: "Award on an RFQ creates a draft order for the winning supplier.", to: "rfq.list" },
      { name: "Material Take-off", how: "Create Purchase Order on a take-off creates a draft order from its lines.", to: "pur.req" },
      { name: "Blanket Orders", how: "A blanket agreement and each release are purchase orders that show in this list too.", to: "pur.blanket" },
      { name: "On Hand", how: "Stock received into the warehouse shows there.", to: "inv.onhand" },
      { name: "Receipts", how: "Every receipt made with Receive goods is listed there with its number, and corrected there with Edit.", to: "inv.receipts" },
      { name: "Job Cost", how: "An order tagged to a project and cost code counts as committed cost.", to: "proj.jobcost" },
      { name: "Approval Rules", how: "A rule for purchase orders above an amount makes Confirm wait for the approver.", to: "approvals.rules" }
    ],
    mistakes: [
      ["Pick a vendor", "There is no supplier to choose. Add one with <i>+ Add a new supplier...</i> or in Vendors."],
      ["Add at least one line", "Every line is empty. Give a line a product, a description or an amount."],
      ["Sent for approval (amount)", "Not an error: an approval rule covers this amount. The order stays a draft until the approver decides; then click Confirm again."],
      ["Cannot receive more than ordered on (line): only (quantity) left on the PO.", "The quantity received is more than is still outstanding on that line. Receive only what is left, or add a new order for the extra."],
      ["Line (name) has no product - add one, or set destination to Site (cost only), to receive it.", "A line without a product cannot go into stock. Give the line a product on the order, or set its Destination to Site."],
      ["Add at least one product with a quantity", "Every line on the Goods Receipt has a zero quantity. Enter what arrived."],
      ["Stock saved, but no stock account is set for this company - Settings, Companies, Stock accounting", "The goods were received but their value was not posted. Set the stock accounts for the company; later receipts will post."],
      ["Someone else changed this purchase order while you had it open. Your changes were not saved - reload the page to get the latest version, then re-enter them.", "Another person saved the same order after you opened it. Reload, then make your change again."],
      ["Nothing to bill yet: everything received on this order is already billed. Receive the goods first, then create the bill.", "Every stocked line's received goods are already on a bill, and no service line is waiting. Receive the next delivery with Receive goods, then click Create Bill again."]
    ],
    tips: [
      "Receive before you bill. The bill is then easy to check against what actually arrived.",
      "Set the Destination before you confirm: Site material never enters stock, so it will not show in On Hand.",
      "The list shows a <b>Project</b> column just before Vendor, with the project's code and then its name, so you can see at a glance which job each order is for. Type a project code in the search box to find its orders, or choose <b>Group by &rsaquo; Project</b> to see every job's orders together. An order with no project leaves the column empty.",
      "To send goods back, open Receive goods from the order and choose Return to vendor. The quantity comes off the line's Received figure (you cannot return more than was received), the goods leave stock, and their value goes back against the goods-received account."
    ]
  },

  "pur.blanket": {
    title: "Blanket Orders",
    what: "A <b>blanket order</b> is a standing agreement with a supplier: the items and prices you have agreed for a period. Each time you need stock, you raise a <b>release</b>, a normal purchase order that copies the agreed lines, and you set the quantity you want now. This screen lists each agreement with how much has been released against it and how much is left.",
    when: [
      "You have agreed yearly prices with a supplier and buy from them in smaller call-offs.",
      "You need another delivery under an existing agreement.",
      "You want to see how much of an agreement has been used."
    ],
    how: [
      "Open <b>Purchase &rsaquo; Orders &rsaquo; Blanket Orders</b> and click <span class='man-key'>+ New blanket agreement</span>. For this example, a restaurant group agrees a year of cooking oil with its supplier: 1,200 cans at 21.00.",
      "You should see <i>Blanket agreement BPO/2026/0001 created, valid for a year</i> and the agreement open as a draft purchase order. Pick the <b>Vendor</b> and check <b>Valid until</b>, which starts a year from today.",
      "Add the line: the cooking oil product, <b>Qty</b> 1,200, <b>Price</b> 21.00, and its tax. Click <span class='man-key'>Save</span>, not Confirm.",
      "Go back to Blanket Orders. You should see the agreement with Agreed at its total, Released 0.00 and Status <b>Active</b>.",
      "When the first delivery is needed, click <span class='man-key'>Release</span> on its row. You should see <i>Release PO/2026/0031 drafted from BPO/2026/0001</i> and the new order open with the same line.",
      "Change <b>Qty</b> to 100 and click <span class='man-key'>Confirm</span>. Receive and bill it like any purchase order.",
      "Back on Blanket Orders you should see Released rise by the release total, with the count of releases in brackets, Remaining fall and the Drawn bar fill."
    ],
    fields: [
      ["Number", "The agreement number, BPO/ then the year and a sequence. It is what marks a purchase order as a blanket.", "auto"],
      ["Vendor", "The supplier on the agreement.", "auto"],
      ["Valid until", "The agreement's <b>Valid until</b> date, set on the agreement itself. A new agreement starts a year from today. Once the date has passed, Status shows Expired.", "auto"],
      ["Agreed", "The agreement's total, from its lines.", "auto"],
      ["Released", "The total of every other purchase order, of any status except cancelled, whose Reference / Note contains this BPO number. The number of such orders is in brackets.", "auto"],
      ["Remaining", "Agreed less Released. It turns red when more has been released than agreed.", "auto"],
      ["Drawn", "A bar showing Released as a share of Agreed.", "auto"],
      ["Status", "<b>Active</b>, <b>Fully drawn</b> when nothing remains, or <b>Expired</b> when the valid-until date has passed.", "auto"]
    ],
    buttons: [
      ["+ New blanket agreement", "Creates a draft purchase order numbered BPO/..., with the note <i>Blanket agreement</i> and Valid until a year from today, and opens it so you can add the vendor and the agreed lines."],
      ["Release", "Creates a draft purchase order for the same vendor with every agreed line at the agreed quantity and price, and the note <i>Release of</i> the BPO number, and opens it."],
      ["Open", "Opens the agreement itself in the purchase order form."]
    ],
    after: "An agreement is only a draft purchase order, so it posts nothing and commits nothing. Each release is a normal purchase order: confirming, receiving and billing it works exactly as on Purchase Orders.",
    links: [
      { name: "Purchase Orders", how: "Agreements and releases are purchase orders and appear in that list too.", to: "po.list" },
      { name: "Vendors", how: "The supplier on the agreement.", to: "vend" },
      { name: "3-Way Match", how: "Confirmed releases are checked there like any order.", to: "pur.match" }
    ],
    mistakes: [
      ["Could not create: (reason)", "The agreement could not be saved, often because your role cannot manage Purchase. Ask an owner to check your role."],
      ["A release does not count in Released", "Its Reference / Note no longer contains the BPO number. Put <i>Release of BPO/...</i> back in the note."],
      ["Released is more than it should be", "A release that was drafted but never used still counts. Delete the unused draft order, or remove the BPO number from its note."],
      ["The agreement shows Receive goods and Create Bill", "The agreement itself was confirmed, so it became a live purchase order. Keep the agreement as a draft and confirm only the releases."]
    ],
    tips: [
      "Save the agreement, never Confirm it.",
      "Set the release quantities before you confirm: a release starts with the whole agreed quantity."
    ]
  },

  "pur.match": {
    title: "3-Way Match",
    what: "The <b>3-way match</b> checks every confirmed purchase order against two other records: what was <b>received</b> and what the supplier <b>billed</b>. It lines them up on quantity, price and value and flags the gaps, such as a bill for more than arrived or a unit price higher than the order. Use it before paying suppliers.",
    when: [
      "Before paying a supplier, to make sure you are paying only for what you ordered and received.",
      "A bill looks higher than expected and you want to see which line differs.",
      "At month end, to find orders received but not yet billed, or billed but not received."
    ],
    how: [
      "Open <b>Purchase &rsaquo; Orders &rsaquo; 3-Way Match</b>. For this example, a hardware wholesaler ordered 200 boxes of screws at 4.00, received 180, and the supplier billed 200 at 4.20.",
      "Read the line under the title. You should see how many lines are over-billed and how many have a price variance, or <i>no exceptions</i>.",
      "Find the order: each order is a heading with its number and supplier, and its lines follow.",
      "On the screws line you should see Ordered 200, Received 180, Billed 200, and Price 4.00 with an arrow to 4.20.",
      "Read Status. It shows <b>Billed &gt; received</b>, because 200 were billed but 180 arrived.",
      "Ask the supplier for a credit for the 20 boxes and the price difference, or correct the draft bill before posting it.",
      "When the bill and the receipt agree, open this screen again. The line should read <b>Matched</b>."
    ],
    fields: [
      ["Item", "The order line's description. For sheets and bars a grey line under it shows the ordered and received quantity converted to m2 or metres.", "auto"],
      ["Ordered", "The quantity on the order line.", "auto"],
      ["Received", "The quantity received so far.", "auto"],
      ["Billed", "The quantity on vendor bills linked to the order, drafts included, for the same product.", "auto"],
      ["Price (PO&rarr;bill)", "The order price. When the average billed price differs, the billed price follows in red.", "auto"],
      ["Ordered value and Billed value", "Quantity times price on the order, and the total of the bill lines.", "auto"],
      ["Status", "<b>Matched</b>: received and billed both cover the order at the order price. <b>Billed &gt; received</b>: more billed than arrived. <b>Price +x%</b>: the bill price differs by more than half a percent. <b>In progress</b>: something received or billed but not all. <b>Not received</b>: nothing yet. <b>Description only</b>: a line with no product.", "auto"]
    ],
    buttons: [
      ["Print", "Prints the report with your browser's print window."]
    ],
    after: "This screen only reads. It changes nothing in your orders, bills or accounts.",
    links: [
      { name: "Purchase Orders", how: "Only confirmed orders appear here; receive goods and create the bill from the order.", to: "po.list" },
      { name: "Bills", how: "Correct a draft bill there, or add a refund for a posted one.", to: "inv.in" },
      { name: "Supplier Payments", how: "Pay a bill once its lines match.", to: "pay.out" }
    ],
    mistakes: [
      ["No confirmed purchase orders yet. Confirm a PO, receive goods, then bill it to see the match here.", "There are no confirmed orders. Draft orders are not checked."],
      ["A line shows Billed &gt; received", "More was billed than arrived, usually on a bill whose quantity was typed or changed by hand. Create Bill bills stocked lines only for what was received. Correct the draft bill, or receive the rest of the goods."],
      ["A bill I typed by hand does not show as billed", "Only bills created from the order are linked to it. Use Create Bill on the order instead of starting a bill from scratch."]
    ],
    tips: [
      "A draft bill already counts as billed here, so you can check it before posting it.",
      "A price variance within half a percent is ignored, so rounding does not raise a flag."
    ]
  },

  "rfq.list": {
    title: "RFQ / Compare Quotes",
    what: "An <b>RFQ</b> (request for quotation) asks several suppliers to price the same items. You list the items, add the suppliers, type in each one's prices as they reply, and Orbit lines them up and highlights the cheapest. <span class='man-key'>Award</span> then creates a draft purchase order for the supplier you choose.",
    when: [
      "Before a larger purchase, to get competing prices.",
      "A take-off or a cut list has produced an RFQ and suppliers' replies are coming in.",
      "You need to show why a supplier was chosen, with a printed comparison."
    ],
    how: [
      "Open <b>Purchase &rsaquo; Procurement &rsaquo; RFQ / Compare Quotes</b> and click <span class='man-key'>New</span>. For this example, a furniture maker needs 60 sheets of 18 mm oak veneer board.",
      "Change the <b>Title</b> to <i>Oak veneer board, spring range</i> and set a <b>Deadline</b> for replies.",
      "Under Items to quote, search for the board in <b>Product</b>, set the size in <b>Measure</b> and type 60 in <b>Qty</b>.",
      "Under Suppliers invited, pick three suppliers one at a time from <i>+ Add a supplier...</i>. You should see a chip for each.",
      "Click <span class='man-key'>Save</span>. You should see a number such as <i>RFQ/2026/0004</i> and the status <b>Sent</b>.",
      "Click <span class='man-key'>Print RFQ</span> and send the printout to each supplier.",
      "As replies come in, type each supplier's price in its column in Compare quotes, in the unit shown in <b>Basis</b>. You should see each Total and the lowest one highlighted.",
      "Click <span class='man-key'>Save</span>, then <span class='man-key'>Award</span> under the supplier you choose. You should see <i>Awarded to</i> the supplier, the draft order number, and the status <b>Awarded</b>.",
      "Open Purchase Orders, check the new draft order and confirm it."
    ],
    fields: [
      ["Title", "What the RFQ is for. It prints as the subject.", "optional"],
      ["Project", "The job the purchase is for, listed as its code and name. It is copied onto the purchase order you award. The printed RFQ shows only the project's code, never its name.", "optional"],
      ["Cost Code", "The budget bucket for job costing. It is copied onto the awarded order and its lines.", "optional"],
      ["Deadline", "The date you need replies by. It prints as <i>Reply by</i>.", "optional"],
      ["Note", "A note added to the printed request after the standard wording.", "optional"],
      ["Status", "<b>Draft</b> for one made by Cut List until it is saved here, <b>Sent</b> once saved, <b>Awarded</b> after Award.", "auto"],
      ["Product (item)", "Search your products. Picking one fills the description and unit and shows the right measure boxes.", "optional"],
      ["Description (item)", "What you want priced. An item needs a product or a description to be kept.", "required"],
      ["Measure (item)", "Width and height in millimetres for sheets and glass, length in metres for bars. Area shows the result.", "optional"],
      ["Unit and Qty (item)", "The unit of measure and how many you need.", "optional"],
      ["Destination (item)", "Warehouse, Factory or Site, copied onto the awarded order to decide where the goods are received.", "optional"],
      ["Suppliers invited", "The vendors asked to quote. Each gets a column in Compare quotes.", "optional"],
      ["Basis (compare)", "What the prices on that item are per, such as per sheet, per m2 or per kg. Change it before typing prices.", "optional"],
      ["Last price (compare)", "What you last paid for the product on a confirmed order, shown in the same basis.", "auto"],
      ["Supplier price and Total (compare)", "Type each supplier's price per the basis. Total is the price turned into a price per item times the quantity; the lowest on the line is highlighted.", "optional"]
    ],
    buttons: [
      ["New", "Starts a blank RFQ."],
      ["Save", "Saves the items, suppliers and prices. A new RFQ gets its number and the status Sent."],
      ["+ Add item", "Adds an item to price. The &times; removes one; +size adds another size of the same item below it."],
      ["Award", "Saves, then creates a draft purchase order for that supplier with each item at their price turned into a price per item, the product's purchase tax, the project and cost code, and marks the RFQ Awarded. The cheapest supplier's button is emphasised."],
      ["Reopen", "On an awarded RFQ. When the purchase order the award made is still a draft, Orbit asks to delete it, then sets the RFQ back to Sent and clears the winner, so awarding again never leaves two orders. When that order is no longer a draft, the RFQ is not reopened: cancel or change the order in Purchase Orders instead."],
      ["Print RFQ", "Prints the request to send suppliers, with a blank column for their price. Each row names its item (the product, with the line's description under it), and the header shows the project's code, never its name."],
      ["Print comparison", "Prints the comparison of every supplier's totals, with the lowest total named."]
    ],
    after: "An RFQ posts nothing. Award creates a draft purchase order, which also posts nothing until it is confirmed, received and billed. Prices you typed are kept, and Vendor Scorecards count how often each supplier's price was the lowest.",
    links: [
      { name: "Purchase Orders", how: "Award creates the draft order there; confirm it to place the order.", to: "po.list" },
      { name: "Material Take-off", how: "Create RFQ on a take-off starts an RFQ with its lines.", to: "pur.req" },
      { name: "Cut List", how: "The shortfall from a cut list becomes a draft RFQ.", to: "pur.cutlist" },
      { name: "Vendor Scorecards", how: "Uses your RFQ prices to score how often each supplier was cheapest.", to: "pur.scorecards" },
      { name: "Procurement Status", how: "Items on RFQs not yet awarded count as Quoted for the project.", to: "pur.procstatus" }
    ],
    mistakes: [
      ["Add vendor contacts first (Contacts).", "No contact is marked as a vendor. Add the suppliers in Vendors, then come back."],
      ["Compare quotes does not appear", "It needs at least one item and one invited supplier. Add both."],
      ["The awarded order has a zero price on a line", "That supplier had no price on the line when you clicked Award. Type the price on the draft order, or Reopen (which deletes the draft order), add the price and award again."],
      ["This RFQ cannot be reopened: (order) is no longer a draft. Cancel or change that order in Purchase Orders instead.", "The order made by the award has been sent or confirmed, so reopening would leave it behind. Work on that order instead, or cancel it and then reopen the RFQ."]
    ],
    tips: [
      "Set the Basis before typing prices. Prices are compared per item, so a price per m2 and a price per sheet line up correctly.",
      "Save after typing prices: Award saves too, but saving first protects replies you have typed."
    ]
  },

  "pur.req": {
    title: "Material Take-off",
    what: "A <b>material take-off</b> is the list of what a construction job needs: bars, sheets, paint, sealant, screws, each with its size, quantity and where it should be delivered. It is its own document, tagged to the project, and it feeds the buying: <span class='man-key'>Create RFQ</span> sends it out for prices, or <span class='man-key'>Create Purchase Order</span> turns it straight into a draft order.",
    when: [
      "A job has been measured and you need to list the material it needs.",
      "You want suppliers to price the whole list, or to order it at last-paid prices.",
      "You want to nest the cuts on the list, or track the job's procurement."
    ],
    how: [
      "Open <b>Purchase &rsaquo; Procurement &rsaquo; Material Take-off</b> and click <span class='man-key'>New</span>. For this example, a shopfitter lists the aluminium and glass for a shop front.",
      "Pick the <b>Project / site</b>, who raised it in <b>Requested by</b>, and the <b>Date</b> the material is needed. Leave <b>Number</b> blank.",
      "On the first line, search for the aluminium profile in <b>Product</b>. You should see the description, a <b>Category</b> of Bars, the unit and the <b>Last ~</b> price fill in.",
      "In <b>Measure</b> type the cut length, 2.4 (metres), and 14 in <b>Qty</b>. Leave <b>Destination</b> on Factory.",
      "Add a line for 6 mm clear glass: in Measure type 1200 by 2100 (millimetres). You should see the area appear. Type 8 in Qty and set Destination to Site.",
      "Click <span class='man-key'>Save</span>. You should see <i>Saved</i>, a number such as <i>MR/2026/0009</i>, and the summary strip counting the items by destination and category.",
      "Click <span class='man-key'>Create RFQ</span> to get prices. You should see the RFQ open with both lines, ready for suppliers.",
      "Or, to order at last-paid prices, click <span class='man-key'>Create Purchase Order</span>. You should see <i>Draft purchase order created - pick the vendor and confirm</i>, and the take-off becomes <b>Ordered</b>."
    ],
    fields: [
      ["Number", "Your take-off reference. Left blank, Orbit numbers it MR/ then the year and a sequence.", "auto"],
      ["Project / site", "The job the material is for. It is copied onto the RFQ or order made from the take-off, and lets Procurement Status and Cut Nesting find it.", "optional"],
      ["Requested by", "Who raised the take-off, from your team.", "optional"],
      ["Date", "When the material is needed. It starts as today.", "auto"],
      ["Note", "Any instructions for whoever buys the material.", "optional"],
      ["Product (on a line)", "Search your products. Picking one fills the description, category, unit and last price, and shows the measure boxes.", "optional"],
      ["Description (on a line)", "What the item is. A line needs a product or a description to be kept.", "required"],
      ["Category (on a line)", "Bars, Sheets, Paint, Sealant, Screws or Misc. Guessed from the product, and used for the summary and the category table in Procurement Status.", "auto"],
      ["Measure (on a line)", "Width and height in millimetres for sheets and glass; length in metres for bars. Cut Nesting uses these sizes.", "optional"],
      ["Qty (on a line)", "How many pieces of that size.", "optional"],
      ["Unit (on a line)", "The unit of measure. <i>+ Add a unit...</i> creates one.", "optional"],
      ["Destination (on a line)", "Warehouse, Factory or Site. Copied onto the RFQ or order, where it decides how the goods are received.", "optional"],
      ["Last ~ (on a line)", "The price last paid for the product on a confirmed purchase order.", "auto"]
    ],
    buttons: [
      ["New", "Starts a blank take-off."],
      ["Save", "Saves the take-off and its lines."],
      ["+ Add a line and +size", "Add an empty line, or another size of the same item right below. The &times; removes a line."],
      ["Create RFQ", "Saves, then creates an RFQ with status Sent, titled <i>From take-off</i> and the number, with the project and every line, and opens it."],
      ["Create Purchase Order", "Saves, checks any approval rule for purchase requisitions against the estimated value, then creates a draft purchase order with no vendor, every line priced at the last price paid or the product cost, marks the take-off Ordered and opens the order."],
      ["Discard", "Goes back to the list without saving."],
      ["Delete", "On a saved take-off that is not ordered. Removes it for good after you confirm."],
      ["Back", "On an ordered take-off, which is read-only. Goes back to the list."]
    ],
    after: "A take-off posts nothing. It shows as Needed in Procurement Status for its project, valued at last-paid prices. The RFQ or purchase order made from it is a separate document; the take-off keeps its own lines.",
    links: [
      { name: "RFQ / Compare Quotes", how: "Create RFQ opens a new RFQ with the take-off's lines.", to: "rfq.list" },
      { name: "Purchase Orders", how: "Create Purchase Order opens a draft order; pick the vendor and confirm.", to: "po.list" },
      { name: "Cut Nesting / Optimiser", how: "Works out how many stock bars and sheets the take-off's cuts need.", to: "pur.nesting" },
      { name: "Procurement Status", how: "Compares what the take-off needs with what is quoted, ordered and received.", to: "pur.procstatus" },
      { name: "Approval Rules", how: "A rule for purchase requisitions makes Create Purchase Order wait for the approver.", to: "approvals.rules" }
    ],
    mistakes: [
      ["Add at least one item first", "The take-off has no lines with a product or description."],
      ["Sent for approval (amount)", "Not an error: an approval rule covers purchase requisitions of this value. No order is created yet; once approved, click Create Purchase Order again."],
      ["Save failed", "Saving an existing take-off did not work, often because your role cannot manage Purchase. Reload and try again."],
      ["The draft order shows the wrong vendor", "The order is created without a vendor and the list then shows the first supplier. Pick the right one before confirming."],
      ["The Status never shows Approved", "No button sets a take-off to Approved. Use an approval rule for purchase requisitions if you need sign-off before ordering."]
    ],
    tips: [
      "Give every line a product where you can: Last price, Category and nesting all need one.",
      "Create RFQ does not lock the take-off, so you can send it for prices and still order later."
    ]
  },

  "pur.cutlist": {
    title: "Cut List (reserve & buy)",
    what: "When your cutting or nesting software produces a list of the material a job needs, paste it here. Orbit matches each line to a product, <b>reserves</b> what you already have in stock for the job, and puts only the <b>shortfall</b> onto a draft RFQ to send suppliers. Orbit does not optimise the cut; for that use Cut Nesting or your own software.",
    when: [
      "Your cutting software has produced a material list for a job.",
      "You want to use stock already on the shelf before buying more.",
      "You want an RFQ for only the material you are missing."
    ],
    how: [
      "Open <b>Purchase &rsaquo; Procurement &rsaquo; Cut List (reserve &amp; buy)</b>. For this example, a window fabricator has a list for a housing block.",
      "Pick the <b>Project</b> and type a <b>Reference</b> such as <i>Cut list 12</i>.",
      "Paste the list into the box, one material per line: a code or name, the quantity and the unit, for example <i>PROF-6063, 120, pcs</i>.",
      "Click <span class='man-key'>Match &amp; preview</span>. You should see a table with each line's matched Product, Needed, Available, Reserve and Short (buy).",
      "Check every Product. Where a line was not matched, pick the product from its list, or leave <i>(no match &ndash; buy as text)</i> to buy it by description.",
      "Read the summary: <i>Will reserve</i> a quantity from stock and put the rest on a draft RFQ.",
      "Click <span class='man-key'>Reserve stock &amp; create RFQ</span>. You should see how many items were reserved and, when something is short, the draft RFQ open with the shortfall lines.",
      "Add the suppliers on the RFQ, type their prices as they reply, and award it."
    ],
    fields: [
      ["Project", "The job the material is for. The reservations and the RFQ are tagged to it.", "optional"],
      ["Reference", "A free reference kept on the reservations and in the RFQ title and note.", "optional"],
      ["Paste rows", "One material per line: code or name, quantity, unit, separated by a tab, comma, semicolon or bar. A line with only spaces is read as the name, then the last number as the quantity and anything after it as the unit.", "required"],
      ["From your list", "The material text as pasted.", "auto"],
      ["Product", "The matched product: an exact code, supplier code or barcode first, then an exact name, then a name that contains the text. Change it if the match is wrong.", "auto"],
      ["Needed and Unit", "The quantity and unit read from the line. The unit falls back to the product's unit.", "auto"],
      ["Available", "Stock on hand less stock already reserved, for the matched product.", "auto"],
      ["Reserve", "The smaller of Needed and Available, reserved for the job.", "auto"],
      ["Short (buy)", "Needed less Reserve. This goes on the RFQ.", "auto"]
    ],
    buttons: [
      ["Match &amp; preview", "Reads the pasted lines, matches them to products and shows the preview. Nothing is saved yet."],
      ["Reserve stock &amp; create RFQ", "Saves a reservation for each line with something to reserve, then creates a draft RFQ titled <i>Cut list shortfall</i> with every short line, and opens it. With no shortfall, it stays on this screen."]
    ],
    after: "A reservation holds the quantity against the job, so it no longer counts as available the next time a cut list is matched. Nothing is posted to your accounts and no stock moves. The draft RFQ posts nothing either; the awarded purchase order is where buying starts.",
    links: [
      { name: "RFQ / Compare Quotes", how: "The shortfall becomes a draft RFQ; add suppliers and award it.", to: "rfq.list" },
      { name: "On Hand", how: "Available is worked out from the stock on hand.", to: "inv.onhand" },
      { name: "Cut Nesting / Optimiser", how: "Works out how many stock bars and sheets a take-off needs, if you do not have cutting software.", to: "pur.nesting" },
      { name: "Material Take-off", how: "An alternative way to list a job's material, with sizes and destinations.", to: "pur.req" }
    ],
    mistakes: [
      ["Paste at least one line", "The box is empty. Paste the material list first."],
      ["Reserve failed: (reason)", "The reservations could not be saved, often because your role cannot manage Purchase. Nothing was reserved; ask an owner to check your role."],
      ["RFQ failed: (reason)", "The reservations were saved but the RFQ was not. Create an RFQ by hand for the shortfall, and do not run the same list again or the stock is reserved twice."],
      ["Available shows 0 for stock you have", "The line matched a different product, or the stock is already reserved by an earlier cut list. Check the Product on the line."],
      ["A quantity looks wrong", "The unit is taken as written, not converted. Paste quantities in the product's own unit."]
    ],
    tips: [
      "Run each list once. Running it again reserves the same stock a second time.",
      "Lines left as buy as text go onto the RFQ by description, with no product."
    ]
  },

  "pur.nesting": {
    title: "Cut Nesting / Optimiser",
    what: "Cut nesting works out how to cut the pieces on a <b>material take-off</b> from your stock bars and sheets with the least waste. For each material it shows how many stock bars or sheets you need, the waste percentage and, for bars, the offcuts left over, which you can keep as remnants on the project.",
    when: [
      "A take-off lists the cut pieces for a job and you want to know how many full bars or sheets to buy.",
      "You want to compare waste with and without rotating pieces, or with a different saw blade.",
      "You want to keep usable bar offcuts on record for another job."
    ],
    how: [
      "Make sure the take-off has sized lines, and that each product has its stock bar length or stock sheet size set. For this example, a joinery firm cuts 20 pieces of 1.4 m timber batten from 6 m lengths.",
      "Open <b>Purchase &rsaquo; Procurement &rsaquo; Cut Nesting / Optimiser</b>.",
      "Set <b>Saw kerf (mm)</b> to the width your blade removes, for example 4, and leave <b>allow rotation</b> ticked for sheets.",
      "Pick the take-off in <b>Take-off to nest</b> and click <span class='man-key'>Optimise cutting</span>.",
      "Read the batten's card. You should see how many pieces are cut on which bar length, <b>Bars needed</b>, <b>Cut waste</b> and <b>Offcuts (m)</b>.",
      "For a sheet material, you should see <b>Sheets needed</b>, <b>Used area</b>, <b>Waste</b> and <b>Sheet area</b>.",
      "Click <span class='man-key'>Record offcuts as remnants</span>. You should see how many offcuts were recorded in the project's Materials &amp; Remnants."
    ],
    fields: [
      ["Saw kerf (mm)", "The width of material each cut removes. It starts at 4. It is added to every piece.", "optional"],
      ["allow rotation", "Lets sheet pieces be turned 90 degrees to fit better. Ticked by default. Bars are not affected.", "optional"],
      ["Take-off to nest", "The take-off whose lines are cut. Its lines need a product set up as a bar, a sheet or glass, and a size.", "required"],
      ["Bars needed and Cut waste", "For bar materials: how many stock bars the pieces fit on, and the leftover length as a share of all bars used. A product with no stock length is taken as 6 m bars.", "auto"],
      ["Offcuts (m)", "The length left on each bar, when more than 5 cm.", "auto"],
      ["Sheets needed, Used area, Waste, Sheet area", "For sheet and glass materials: how many stock sheets, the area of the pieces, the waste share and the area of the sheets used.", "auto"]
    ],
    buttons: [
      ["Optimise cutting", "Packs the take-off's pieces onto stock bars and sheets and shows the result for each material. Nothing is saved."],
      ["Record offcuts as remnants", "Shown when there are bar offcuts. Saves each offcut as a remnant in stock on the take-off's project, in Materials &amp; Remnants."]
    ],
    after: "Optimising saves nothing and posts nothing. Recording offcuts adds remnant items to the project's Materials &amp; Remnants; it does not move stock or post any value.",
    links: [
      { name: "Material Take-off", how: "The take-off supplies the pieces and their sizes.", to: "pur.req" },
      { name: "Materials &amp; Remnants", how: "Recorded offcuts are listed there against the project.", to: "proj.materials" },
      { name: "Products", how: "Set each product's stock bar length or stock sheet size there.", to: "products" }
    ],
    mistakes: [
      ["No take-offs yet. Create a Material Take-off with sized lines, then optimise its cutting here.", "There is no take-off to nest. Create one first."],
      ["No nestable lines. Nesting needs sized bar or sheet/glass products (with a stock length or sheet size on the product) and cut dimensions on the take-off lines.", "None of the take-off's lines has a bar, sheet or glass product with a size. Add the sizes on the take-off, and the stock size on the product."],
      ["set the product's stock sheet size (W x H) to nest", "The sheet product has no stock sheet size. Set it on the product, then optimise again."],
      ["This take-off has no project - open it and set a project to record remnants.", "Remnants belong to a project. Set the Project / site on the take-off and save it."],
      ["No bar offcuts to record", "Only bar offcuts are recorded; sheet results have none to save."]
    ],
    tips: [
      "Bar packing is close to the best possible. Sheet packing is a quick practical layout, good for estimating, not a replacement for dedicated nesting software on complex jobs.",
      "Each take-off line's quantity is the number of pieces of that size."
    ]
  },

  "pur.procstatus": {
    title: "Procurement Status",
    what: "Procurement Status shows, for one project, how its material is progressing: what the take-offs say it <b>needs</b>, what is out for <b>quote</b>, what is <b>ordered</b> on purchase orders and what has been <b>received</b>, against the project's cost budget. It is a single page per project with totals, a funnel, a split by destination and a table by category.",
    when: [
      "You want to know whether a job's material has been ordered and delivered.",
      "You suspect a job is ordering more material than its budget allows.",
      "A progress meeting needs a quick picture of procurement on one project."
    ],
    how: [
      "Open <b>Purchase &rsaquo; Procurement &rsaquo; Procurement Status</b>. For this example, a contractor checks a school extension.",
      "Pick the project in the box at the top right. It remembers the last project you looked at.",
      "Read the cards: Needed, Quoted, Ordered, Received and, when the project has a budget, Cost budget.",
      "Read the <b>Procurement funnel</b>. You should see Ordered as a percentage of Needed, and Received as a percentage of Ordered.",
      "If a red banner says ordered material is over the project cost budget, open Job Cost to see which cost code is over.",
      "Read <b>By category</b> to see which kind of material, such as Sheets or Bars, is behind."
    ],
    fields: [
      ["Project", "The project to show.", "required"],
      ["Needed", "Every take-off line for the project, valued at the price last paid for the product or, failing that, its cost.", "auto"],
      ["Quoted", "Lines on the project's RFQs that are not yet awarded, valued the same way.", "auto"],
      ["Ordered", "Lines on the project's purchase orders that are sent or confirmed, at their order price. Drafts are not counted.", "auto"],
      ["Received", "The received quantity on those lines, at the order price.", "auto"],
      ["Cost budget", "The total of the project's cost budget lines.", "auto"],
      ["Needed, by destination", "The Needed value split into warehouse, factory and site.", "auto"],
      ["By category", "Needed, Ordered and Received per category: Bars, Sheets, Paint, Sealant, Screws or Misc.", "auto"]
    ],
    buttons: [],
    after: "This screen only reads. It changes nothing.",
    links: [
      { name: "Material Take-off", how: "Take-off lines tagged to the project are what it needs.", to: "pur.req" },
      { name: "RFQ / Compare Quotes", how: "Unawarded RFQ lines for the project count as Quoted.", to: "rfq.list" },
      { name: "Purchase Orders", how: "Confirmed orders for the project count as Ordered and Received.", to: "po.list" },
      { name: "Job Cost", how: "Shows the budget against committed and actual cost by cost code.", to: "proj.jobcost" },
      { name: "Projects", how: "The cost budget is set on the project.", to: "proj.list" }
    ],
    mistakes: [
      ["Nothing procured for this project yet. Build a Material Take-off, then raise an RFQ or PO.", "No take-off, RFQ or order is tagged to this project. Check the Project on those documents."],
      ["Ordered material (amount) is over the project cost budget (amount).", "Orders for the project add up to more than its whole cost budget. Review the orders or the budget."],
      ["Ordered stays at zero after raising an order", "The order is still a draft. Confirm it, and check it has the project set."],
      ["The screen says there are no projects", "The company has no projects yet. Create a project first."]
    ],
    tips: [
      "Needed and Quoted are estimates at last-paid prices; Ordered and Received use the real order prices."
    ]
  },

  "pur.prices": {
    title: "Supplier Prices",
    what: "Every price a supplier gave you, in one list: the item, who sells it, where it comes from, the price in its own currency and in your company currency, and what the price includes. Use it to compare the same goods from several suppliers and countries.",
    when: [
      "You are pricing a job and want the latest price of a material.",
      "The same item is sold by suppliers in different countries and you want to see them side by side.",
      "You want to check how old a price is before you rely on it."
    ],
    how: [
      "Open <b>Purchase &rsaquo; Procurement &rsaquo; Supplier Prices</b>. For this example, a cafe chain compares takeaway cups.",
      "Search for the item, or group by <b>Type</b> to open one kind of goods.",
      "Turn on the filter <b>Current prices</b>, so prices that were replaced are left out.",
      "Group by <b>Item</b>, then compare <b>Origin</b>, <b>Terms</b> and the price in your company currency. You should see one row for each supplier's price.",
      "Click a row to open the product. Add or remove prices there, under <b>Suppliers &amp; prices</b>."
    ],
    fields: [
      ["Origin", "The country the goods come from, which can differ from the supplier's own country. Empty when nobody typed it.", "optional"],
      ["Price and Currency", "What the supplier asked, in the supplier's currency.", "auto"],
      ["In your company currency", "The same price at the latest exchange rate. It says <i>no rate</i> when that currency has no exchange rate.", "auto"],
      ["Per", "What the price is for: each, sheet, m2, kg and so on.", "auto"],
      ["Terms", "What the price includes, for example EXW for the factory door or CIF with sea freight. Compare prices with the same terms.", "optional"],
      ["Valid from and Replaced on", "The day the price started, and the day a newer price from the same supplier took its place.", "auto"],
      ["Reference", "The purchase order, or the supplier's quote number.", "auto"]
    ],
    buttons: [
      ["A row", "Opens the product."]
    ],
    after: "This screen only reads. Prices change on the product, or when a purchase order is confirmed.",
    links: [
      { name: "Purchase Orders", how: "Confirming an order records its prices here.", to: "po.list" },
      { name: "RFQ / Compare Quotes", how: "Asks several suppliers for the same list.", to: "rfq.list" },
      { name: "Vendor Scorecards", how: "Shows how often a supplier was the cheapest.", to: "pur.scorecards" }
    ],
    mistakes: [
      ["A supplier abroad looks cheaper", "Look at Terms. A price at the factory door leaves out freight, customs and insurance."],
      ["The price in your company currency says no rate", "Add an exchange rate for that currency in Accounting."]
    ],
    tips: [
      "Put the supplier's quote number on each price, so you can find the offer again."
    ]
  },

  "pur.scorecards": {
    title: "Vendor Scorecards",
    what: "Vendor Scorecards grade every supplier from A to D on the records you already have: how much of what you ordered they delivered, whether they delivered on time, how often their RFQ price was the cheapest, and how many returns you made to them. There is nothing to type; it reads your purchase orders, receipts and RFQ prices.",
    when: [
      "You are choosing between suppliers for a new order.",
      "A supplier review is due and you want figures rather than impressions.",
      "You want to see how much you spend with each supplier in a period."
    ],
    how: [
      "Open <b>Purchase &rsaquo; Procurement &rsaquo; Vendor Scorecards</b>. For this example, a grocery wholesaler reviews its produce suppliers.",
      "Pick the period at the top right: Last 12 months, Last 24 months or All time.",
      "Read the tiles: Vendors scored, Spend (period), Avg on-time and Open late orders.",
      "Read the table, best grade first. You should see each supplier's Grade, Orders, Spend, Fill, On-time, Price win, Late and Returns.",
      "A dash means there is not enough history for that measure, such as a supplier never invited to an RFQ.",
      "Click a supplier's row to open their vendor record."
    ],
    fields: [
      ["Period", "Which orders count, by order date. The choice is kept while you use Orbit.", "optional"],
      ["Grade", "A for a score of 85 or more, B for 70, C for 50, D below. The score weighs on-time 40%, fill 30%, price win 20%, plus 10 points, less 4 points per return up to five. A measure with no history counts as 70 for on-time and fill and 60 for price.", "auto"],
      ["Orders and Spend", "Sent and confirmed purchase orders in the period, and their total converted to your company currency.", "auto"],
      ["Fill", "Quantity received as a share of quantity ordered.", "auto"],
      ["On-time", "Fully received orders delivered on or before the order's promised date. The purchase order form has no promised-date field, so unless your orders carry one from an import, this shows a dash.", "auto"],
      ["Price win", "Of the RFQ lines where at least two suppliers gave a price, how often this supplier's was the lowest.", "auto"],
      ["Late", "Orders past their promised date and not fully received. It needs the same promised date, so it usually shows 0.", "auto"],
      ["Returns", "Receipts recorded as a return to this supplier.", "auto"],
      ["Last order", "The date of the supplier's latest order in the period.", "auto"]
    ],
    buttons: [
      ["A supplier's row", "Opens that vendor's record."]
    ],
    after: "This screen only reads. It changes nothing.",
    links: [
      { name: "Vendors", how: "Click a row to open the supplier's record.", to: "vend" },
      { name: "Purchase Orders", how: "Sent and confirmed orders and their received quantities drive Fill and Spend.", to: "po.list" },
      { name: "RFQ / Compare Quotes", how: "Prices typed on RFQs drive Price win.", to: "rfq.list" }
    ],
    mistakes: [
      ["No confirmed purchase orders in this period yet. Confirm a PO and receive goods against it, and vendors will start to score here.", "No sent or confirmed orders fall in the period. Pick a longer period, or confirm your orders."],
      ["Every supplier has a similar grade", "With little history most measures fall back to the neutral values. Grades become meaningful as orders are received and RFQs are priced."]
    ],
    tips: [
      "Invite suppliers to RFQs and type every price, even the losing ones: that is what builds Price win."
    ]
  },

  "pur.sccert": {
    title: "Subcontract Certificates",
    what: "A <b>subcontract certificate</b> values the work a subcontractor has done on a construction job so far. You enter the cumulative percentage complete; Orbit works out the gross value, holds back the retention, takes off what earlier certificates already certified, and shows what is payable now. Once certified, <span class='man-key'>Create vendor bill</span> turns it into a draft bill you owe the subcontractor.",
    when: [
      "A subcontractor submits a monthly progress claim.",
      "You need to certify work done and hold back retention.",
      "A certified amount needs to become a bill for payment."
    ],
    how: [
      "Make sure the subcontract exists in <b>Subcontracts</b> with its vendor, amount and retention percentage. For this example, a builder has a 120,000.00 electrical subcontract with 5% retention, and certified 30% last month.",
      "Open <b>Purchase &rsaquo; Procurement &rsaquo; Subcontract Certificates</b> and click <span class='man-key'>New</span>.",
      "Pick the <b>Subcontract</b>. You should see the Subcontractor and the Subcontract value fill in.",
      "Type <i>SC-IPC-02</i> in <b>Certificate No.</b>, set the valuation <b>Date</b>, and type 45 in <b>Percent complete</b>.",
      "Read the Valuation. You should see Gross work to date 54,000.00, Less retention 2,700.00, Net to date 51,300.00, Less previously certified 34,200.00 and Payable this certificate 17,100.00.",
      "Click <span class='man-key'>Save</span>, then <span class='man-key'>Certify</span>. The stage moves to <b>Certified</b> and the values are locked.",
      "Click <span class='man-key'>Create vendor bill</span>. You should see <i>Draft vendor bill created - retention booked to 4010</i> and the draft bill for 17,100.00 open.",
      "Check the bill and post it from Bills."
    ],
    fields: [
      ["Subcontract", "The subcontract being valued. Chosen only on a new certificate.", "required"],
      ["Subcontractor", "The subcontract's party, shown for reference.", "auto"],
      ["Certificate No.", "This certificate's number, such as SC-IPC-02. It goes on the bill.", "optional"],
      ["Subcontract value", "The agreed amount of the subcontract.", "auto"],
      ["Date", "The valuation date or period end. It also dates the bill.", "auto"],
      ["Percent complete", "The cumulative share of the whole subcontract done to date, not this month's share.", "required"],
      ["Gross work to date", "Subcontract value times percent complete.", "auto"],
      ["Less retention", "Gross work to date times the subcontract's retention percentage.", "auto"],
      ["Net to date", "Gross work to date less retention.", "auto"],
      ["Less previously certified", "Net to date on the latest certified or billed certificate for the same subcontract.", "auto"],
      ["Payable this certificate", "Net to date less previously certified. This is the bill amount.", "auto"]
    ],
    buttons: [
      ["New", "Starts a certificate."],
      ["Save", "Saves the certificate and its valuation as a draft."],
      ["Discard", "Goes back to the list."],
      ["Certify", "On a saved draft. Saves and marks it Certified, which locks the number, date and percentage."],
      ["Create vendor bill", "On a certified certificate. Creates a draft vendor bill for the payable amount, tagged to the subcontract's project, books the retention added since the last certificate, marks the certificate Billed and opens the bill."]
    ],
    after: "Certifying posts nothing. Create vendor bill creates a draft bill to the subcontract's vendor with one line on account 6100 (or 6000), which counts in what you owe once posted. It also posts a journal entry for the new retention: debit 6100, credit 4010 retention payable. That entry is only made when both accounts and a MISC journal exist.",
    links: [
      { name: "Subcontracts", how: "Set up the subcontract, its vendor, amount and retention there first.", to: "sc.list" },
      { name: "Bills", how: "The draft bill opens there; post it and pay it.", to: "inv.in" },
      { name: "Retention", how: "Shows the retention you hold from subcontractors.", to: "proj.retention" },
      { name: "Job Cost", how: "The posted bill is actual cost on the project.", to: "proj.jobcost" }
    ],
    mistakes: [
      ["No subcontracts yet. Create one first (Projects &rsaquo; Subcontracts), then certify progress here.", "There is no subcontract to certify. Create it in Subcontracts."],
      ["Set a Vendor on the subcontract first.", "The subcontract has no vendor to bill. Open it in Subcontracts, set the vendor and save, then try again."],
      ["Save failed", "Saving an existing certificate did not work, often because your role cannot manage Purchase. Reload and try again."],
      ["The retention entry is missing", "Account 6100 or 4010, or the MISC journal, does not exist in the company, so the entry was skipped. The bill was still created."]
    ],
    tips: [
      "Always type the cumulative percentage. Orbit takes off what was certified before.",
      "Certify certificates in date order: previously certified comes from the latest earlier one."
    ]
  },

  "shp.list": {
    title: "Shipments",
    what: "A <b>shipment</b> tracks goods on their way to you, usually an import, from booking to arrival, customs clearance and receipt. It also builds the <b>landed cost</b>: freight, insurance, duty and clearing are spread over the goods by value, so each item goes into stock at what it really cost you to get it onto the shelf.",
    when: [
      "You have booked goods from an overseas supplier and want to track the container.",
      "You want freight, duty and clearing costs included in the value of the stock.",
      "A shipment has arrived or cleared customs and needs receiving into stock."
    ],
    how: [
      "Open <b>Purchase &rsaquo; Logistics &rsaquo; Shipments</b> and click <span class='man-key'>New</span>. For this example, a homeware importer ships ceramic mugs worth 8,000.00.",
      "Type the container number as the shipment ref at the top, or leave it blank for an automatic SHP number. Pick the <b>Supplier</b>, <b>Mode</b> Sea and <b>Incoterm</b> FOB.",
      "Fill in <b>Container no.</b>, <b>BL / AWB no.</b>, the ports and the <b>ETD</b> and <b>ETA</b> dates.",
      "Under Goods on this shipment, choose the purchase order in <i>+ Import lines from a PO...</i>. You should see its lines added with their Goods value.",
      "Under Landed cost buildup, type Freight 1,200.00, Insurance 80.00, Customs duty 640.00 and Clearing / handling 80.00.",
      "Read the totals. You should see Goods value 8,000.00, the extra costs 2,000.00 and Total landed cost 10,000.00 (x1.25). Each line's Landed value is its Goods value times 1.25.",
      "Click <span class='man-key'>Save</span>. You should see <i>Shipment saved</i>. Change <b>Status</b> as it moves, and save each time.",
      "When the status is saved as Arrived or Customs cleared, click <span class='man-key'>Create goods receipt</span>. The Goods Receipt page opens with the products at their landed unit cost; lines imported from the purchase order show how much is still to receive on it.",
      "Check the quantities and click <span class='man-key'>Confirm receipt</span>. You should see the receipt number and <i>Shipment marked Received</i>, the shipment opens again with the status Received, and the purchase order's Received column goes up."
    ],
    fields: [
      ["Shipment ref", "The name for the shipment, such as a container number. Left blank, Orbit numbers it SHP- and a sequence.", "auto"],
      ["Supplier", "Who the goods come from. It is copied onto the goods receipt.", "optional"],
      ["Project", "The job, if the whole shipment is for one.", "optional"],
      ["Mode", "Sea, Air or Land.", "optional"],
      ["Incoterm", "Who is responsible for the goods at each stage: EXW, FCA, FOB, CFR, CIF, CPT, CIP, DAP, DPU or DDP.", "optional"],
      ["Status", "Booked, In transit, Arrived, Customs cleared, Received or Cancelled. It starts as Booked.", "optional"],
      ["Container no., BL / AWB no., Vessel / flight, Carrier", "The shipping references. BL is the bill of lading for sea, AWB the air waybill. Carrier is the shipping line or airline.", "optional"],
      ["Forwarder", "The freight forwarder handling the shipment, picked from your vendors. Picking a freight quote fills it in.", "optional"],
      ["Customs status", "Free text, such as <i>under clearance</i>.", "optional"],
      ["Customs declaration no. and Released by customs on", "The customs declaration number and the day customs released the goods.", "optional"],
      ["Tracking no., Forwarder booking and Supplier documents", "The numbers your forwarder and supplier quote in their emails: a tracking number (TN 1078131522, an AWB, a supplier's TR 1207430), the forwarder's booking (S2600426900), the supplier's invoice and packing list numbers (SINV060481, PSL082745), separated by commas. Any email, in any company of the group, that quotes one of them, or the container or BL number, is linked to this shipment by itself and shows under Correspondence. Orbit fills them from the notes of shipments created before this field existed.", "optional"],
      ["Shipping documents", "The six import papers: bill of lading or air waybill, commercial invoice, packing list, certificate of origin, insurance certificate, customs declaration. Each is ticked by itself when an attachment of this shipment's emails is that paper, recognised by its file name (\"Packing List.pdf\", \"COO.pdf\") or by the shipment's own numbers (a file named with the BL number is the BL). Click the file to open it, or the email it came in. For a paper received another way (by courier, on paper), tick <b>Received anyway</b>. A paper still marked <b>!</b> is missing: chase it before the goods arrive.", "auto"],
      ["Freight quotes", "Every forwarder offer for this shipment: forwarder, quote ref, date, valid until, transit days, amount and currency. Tick <b>Pick</b> on the one you accept; its amount is copied into Freight when it is in the same currency.", "optional"],
      ["Bills for this shipment", "Vendor bills tied to this shipment, such as the forwarder's freight bill, the clearing agent's bill or the customs receipt, with the total billed so far per currency. Shown once the shipment is saved.", "optional"],
      ["Port of loading and Port of discharge", "Where the goods leave and arrive. Port of discharge has a default on a new shipment; change it to your port.", "optional"],
      ["ETD (departure), ETA (arrival), Actual arrival", "The planned departure and arrival dates, and the real arrival. The list is sorted by ETA.", "optional"],
      ["Freight, Insurance, Customs duty, Clearing / handling", "The costs of getting the goods to you, in your company currency. Together they are spread over the goods by value.", "optional"],
      ["Product and Description (goods)", "What is on the shipment. Only lines with a product go onto the goods receipt.", "optional"],
      ["Qty and Unit (goods)", "How many, and the unit.", "optional"],
      ["Goods value (goods)", "The purchase value of the line. Imported PO lines use quantity times the order price.", "optional"],
      ["Landed value (goods)", "Goods value times the landed cost factor.", "auto"],
      ["Notes", "Anything else worth keeping.", "optional"]
    ],
    buttons: [
      ["New", "Starts a shipment."],
      ["Save", "Saves the shipment and its goods."],
      ["Discard", "Goes back to the list."],
      ["+ Import lines from a PO...", "Adds the lines of a draft, sent or confirmed purchase order as goods."],
      ["+ Add item", "Adds an empty goods line. The &times; removes one."],
      ["+ Add quote", "Adds a freight quote line. The &times; removes one."],
      ["+ Tie a vendor bill to this shipment...", "Links a vendor bill or refund that is not tied to another shipment. The &times; next to a linked bill unties it; the bill itself is not changed."],
      ["Create goods receipt", "Shown when the saved status is Arrived or Customs cleared. Saves, then opens a Goods Receipt with each product line at its landed unit cost, going to the warehouse. Lines imported from a purchase order stay linked to that order line: the receipt adds to the order's Received quantity, cannot take more than is still outstanding, and lines already fully received are left off. The shipment is marked Received only when you confirm the receipt; Discard takes you back to the shipment as it was."],
      ["Delete", "On a saved shipment. Removes it for good after you confirm."],
      ["Filters and Group By (list)", "Show In transit, At port / customs, Cleared or Received shipments, or gather them by status or supplier."]
    ],
    after: "Saving a shipment posts nothing. Confirming the goods receipt puts the products into stock and posts their value at the landed unit cost: debit stock, credit the goods received account, and marks the shipment Received. A receipt whose lines were imported from one purchase order is filed under that order's Receipts. The freight, duty and clearing costs are not posted by the shipment itself.",
    links: [
      { name: "Shipments board", how: "The same shipments as columns by status.", to: "shp.board" },
      { name: "Purchase Orders", how: "Import an order's lines onto the shipment.", to: "po.list" },
      { name: "On Hand", how: "Received goods show there at their landed cost.", to: "inv.onhand" },
      { name: "Vendors", how: "The supplier of the shipment.", to: "vend" }
    ],
    mistakes: [
      ["Save failed", "Saving an existing shipment did not work, often because your role cannot manage Purchase. Reload and try again."],
      ["Items failed: (reason)", "The shipment was saved but its goods lines were not. Check the lines and save again."],
      ["Pick one freight quote only", "More than one quote is ticked. Untick all but the accepted one and save again."],
      ["This quote is in (currency) and the shipment in (currency)", "The picked quote was not copied into Freight because the currencies differ. Type the Freight amount in the shipment currency."],
      ["Create goods receipt is not shown", "The status saved on the shipment is not Arrived or Customs cleared. Set the Status, click Save, and the button appears."],
      ["Cannot receive more than ordered on (line): only (quantity) left on the PO.", "Part of that order line was already received, for example with Receive goods on the order. Lower the quantity to what is left."],
      ["No line on this shipment has a product, so there is nothing to receive into stock.", "Pick a product on each goods line you stock, save the shipment, and click Create goods receipt again."]
    ],
    tips: [
      "Enter all the extra costs before receiving: the landed cost is fixed on the receipt at that moment.",
      "Lines without a product are left off the receipt, so pick a product for every item you stock."
    ]
  },

  "shp.board": {
    title: "Shipments board",
    what: "The Shipments board shows every shipment as a card in a column for its status: Booked, In transit, Arrived, Customs cleared and Received. Each column shows how many shipments it holds and their total landed value, so you can see at a glance what is on the water and what is waiting at the port. Cancelled shipments are left off.",
    when: [
      "You have several shipments moving at once and want the overall picture.",
      "You want to see how much stock value is still in transit.",
      "You want to jump into a shipment to update it."
    ],
    how: [
      "Open <b>Purchase &rsaquo; Logistics &rsaquo; Shipments board</b>. For this example, a clothing importer has five containers on the way.",
      "Read the column headers. You should see the count and the total landed value in each status.",
      "Read a card: the shipment ref, supplier, mode and container number, ETA and landed value.",
      "Click the card for the container that has arrived. The shipment opens.",
      "Change its <b>Status</b> to Arrived and click <span class='man-key'>Save</span>.",
      "Open the board again. You should see the card in the Arrived column."
    ],
    fields: [
      ["Columns", "One per status, in order. The number is how many shipments, the amount their total landed value.", "auto"],
      ["Card", "Shipment ref, supplier, mode and container number, ETA and landed value. Cards are sorted by ETA.", "auto"]
    ],
    buttons: [
      ["New shipment", "Opens a blank shipment."],
      ["List view", "Opens the Shipments list."],
      ["A card", "Opens that shipment. Cards cannot be dragged; change the status on the shipment itself."]
    ],
    after: "The board only reads. Status changes are made and saved on the shipment.",
    links: [
      { name: "Shipments", how: "The same shipments as a list, where each one is edited.", to: "shp.list" }
    ],
    mistakes: [
      ["A shipment is missing from the board", "Its status is Cancelled, which has no column. Open it from the Shipments list."],
      ["A card sits in the wrong column", "The status was changed but not saved. Open the shipment, set the Status and click Save."]
    ],
    tips: [
      "The landed values include freight, insurance, duty and clearing already entered on each shipment."
    ]
  },

  "crm.pipe": {
    title: "Pipeline",
    what: "The Pipeline shows every open sales opportunity (a <b>lead</b>) as a card in a column for its stage, such as New, Qualified, Proposition and Won. Each column shows how many leads it holds and their expected revenue, and the top of the page shows the total open pipeline, a <b>weighted forecast</b>, where each deal counts at its probability, and what is already won. Click a card to work the lead.",
    when: [
      "You want to see all the deals you are chasing, stage by stage.",
      "You need a realistic forecast of the sales likely to come in.",
      "You want to open a lead to log a call, move its stage or turn it into a quotation."
    ],
    how: [
      "Open <b>CRM &rsaquo; Pipeline</b>. For this example, a cleaning services company is chasing office contracts.",
      "Read the two figures at the top: Open pipeline and Weighted forecast. A 20,000.00 contract at 25% counts 5,000.00 in the forecast.",
      "Click <span class='man-key'>New</span> to add a lead. Type <i>Harbour offices, weekly clean</i> as the opportunity name and the contact's name and phone.",
      "Type 18,000.00 in <b>Expected revenue</b> and 30 in <b>Probability</b>, then click <span class='man-key'>Save</span>. You should see the Pipeline again with the card in the first column.",
      "Click the card. The lead opens.",
      "After the site visit, click <b>Qualified</b> in the stage bar at the top of the lead. You should see <i>Stage updated</i>.",
      "Go back to the Pipeline. You should see the card under Qualified and the column totals updated."
    ],
    fields: [
      ["Open pipeline", "The expected revenue of every active lead that is not in a won stage, with the count in brackets.", "auto"],
      ["Weighted forecast", "Each of those leads' expected revenue times its probability, added up.", "auto"],
      ["Won", "The expected revenue of active leads in a stage marked as a won stage, with the count in brackets. They are left out of Open pipeline and the forecast.", "auto"],
      ["Stage columns", "One per stage in the order set in Stages, each with the count and total expected revenue.", "auto"],
      ["Card", "The opportunity name, the customer or contact name, and the expected revenue with its probability.", "auto"]
    ],
    buttons: [
      ["New", "Opens a blank lead."],
      ["A card", "Opens the lead. Cards cannot be dragged; change the stage by clicking it in the stage bar on the lead."],
      ["A column name", "Opens that stage so you can rename it, move it left or right with Order, or mark it as a won stage. Only roles that manage CRM can click it; for others the name is plain text."],
      ["+ New column", "Adds a stage at the right end of the board, for example To follow up. Give it a name and click Save. Shown only to roles that manage CRM."]
    ],
    after: "Apart from adding and renaming columns, the Pipeline only reads. Leads are changed on the lead itself, and nothing here touches your accounts.",
    links: [
      { name: "Leads", how: "The same leads as a table you can filter, group and edit in place.", to: "crm.leads" },
      { name: "Stages", how: "The columns of the pipeline and their order.", to: "crm.stages" },
      { name: "Quotations", how: "Create Quotation on a lead starts a quotation for its customer.", to: "so.list" },
      { name: "Tenders", how: "Create Tender on a lead starts a priced bid.", to: "est.list" }
    ],
    mistakes: [
      ["An archived lead is not on the board", "The Pipeline shows only active leads. Find archived ones in Leads with the Lost filter."],
      ["A won deal still counts in Open pipeline", "Its stage is not marked as a won stage. Open Stages, open the stage and set Won stage to Yes. Archive a lost lead to take it out of the figures."]
    ],
    tips: [
      "The first time the Pipeline opens with no stages, Orbit creates New, Qualified, Proposition and Won for you.",
      "Keep probabilities honest: the weighted forecast is only as good as they are."
    ]
  },

  "crm.web": {
    title: "Website leads",
    what: "<b>Website leads</b> is where the forms on your connected website arrive: people who sent the contact form, and people who asked for a document such as a company profile or a catalogue. Each one is a lead, kept here with exactly what the person sent until you decide it belongs in the <b>Pipeline</b>.",
    when: [
      "Someone filled in a form on your website and needs an answer.",
      "You want to see who has not been contacted yet.",
      "You sent the company profile somebody asked for and want to mark it.",
      "An enquiry turns out to be real work and should join the pipeline."
    ],
    how: [
      "Open <b>CRM &rsaquo; Website leads</b>. The newest is at the top. In this example, an architect asked for your company profile.",
      "Click the row. Under <b>What they sent</b> you see the document they want, the page they were on, their language and their message.",
      "Send them the profile, then click <span class='man-key'>Profile sent</span> at the top. You should see <i>Status: Profile sent</i>, and a new line under <b>History</b> with your name and the time.",
      "Type what you learned in <b>Notes</b>, and use <span class='man-key'>+ Log activity</span> to set a follow-up date.",
      "They call back with a project. Click <span class='man-key'>Add to pipeline</span>. You should see the lead open in the pipeline's first stage, where you can quote it."
    ],
    fields: [
      ["Status", "New, Contacted, Profile sent, Won or Lost. Click one at the top of the lead, or change it in the list. Won sets the probability to 100%. Lost takes the lead off the pipeline board; choosing another status brings it back.", "required"],
      ["Assigned to", "Who looks after the lead. It starts with the person who looks after that client, or your company's usual lead owner. That person gets a notification.", "optional"],
      ["Name, Company, Email, Phone", "Filled in from the form. Correct them if needed; keep an email or a phone number.", "required"],
      ["Known contact", "The contact this person already is in Orbit. It is linked on arrival when the email address, or else the phone number, is the same.", "auto"],
      ["What they sent", "The form as it was sent. It never changes, whatever you edit above it. <b>Email alert</b> says whether your team was emailed.", "auto"],
      ["Notes", "Your team's own notes.", "optional"],
      ["History", "Every change of status, person and pipeline stage, and when notes or details were edited, with who did it.", "auto"]
    ],
    buttons: [
      ["Email alerts", "For whoever manages the CRM: the email addresses that get a message about every new lead."],
      ["Save", "Saves the details and notes, and goes back to the list."],
      ["Discard", "Goes back to the list without saving."],
      ["Add to pipeline", "Saves the lead and puts it in the first stage of the pipeline."],
      ["Open in pipeline", "Shown once the lead is in the pipeline. Opens the full lead, with quotations, tenders and photos."],
      ["+ Log activity", "Records a call, email, meeting, note or task."],
      ["Delete", "Removes the lead for good after you confirm. Lost is usually better."],
      ["Filters and Group By", "Show one status, one type or only yours, or group the list."]
    ],
    after: "A website lead changes nothing in your accounts. It is not counted in the pipeline's figures until you add it. The lead is saved before anyone is emailed; if an email does not go out, Orbit tries again by itself. An erased person is erased here too.",
    links: [
      { name: "Pipeline", how: "Add to pipeline puts the lead on this board.", to: "crm.pipe" },
      { name: "Leads", how: "Every lead, website or not, as one table.", to: "crm.leads" },
      { name: "Analytics", how: "How visitors use the website. It is never linked to a named lead.", to: "web.analytics" }
    ],
    mistakes: [
      ["Nobody was emailed about a lead", "Open <b>Email alerts</b> and check the addresses. The lead's own <b>Email alert</b> line shows the reason if one failed."],
      ["Your role cannot change this lead.", "Your role may only view the CRM. Ask whoever manages the team."],
      ["A colleague does not see a lead", "When someone's client list is private, they see the leads assigned to them, shared with them or assigned to nobody."]
    ],
    tips: ["Clicking a status also saves anything you typed on the lead."]
  },

  "crm.leads": {
    title: "Leads",
    what: "A <b>lead</b> (opportunity) is a chance to win work: who it is, where, how they stand, what you have quoted and what happens next. This list shows every lead as a table you can filter, group and edit in place; opening one shows the full record with its people, photos and activity. From a lead you create the customer, a quotation, a tender or an event in one click.",
    when: [
      "A new enquiry comes in and needs recording.",
      "You are planning a round of visits and want the leads by area.",
      "You want every lead with a next action due, or those never contacted.",
      "A lead is ready to become a customer, a quotation, a tender or an event."
    ],
    how: [
      "Open <b>CRM &rsaquo; Leads</b> and click <span class='man-key'>New</span>. For this example, a landscaping firm records a hotel garden redesign.",
      "Type <i>Seaview Hotel gardens</i> in the opportunity name, then the <b>Contact name</b>, <b>Email</b> and <b>Phone</b>.",
      "Type 45,000.00 in <b>Expected revenue</b>, 20 in <b>Probability</b> and <i>Referral</i> in <b>Source</b>.",
      "Fill in <b>Area</b>, <b>How they stand</b> such as <i>Interested</i>, and <b>Next action</b> <i>Site visit</i> with its <b>Owner of it</b> and <b>By when</b>.",
      "Click <span class='man-key'>Save</span>. You should see <i>Saved</i> and the Pipeline with the new card.",
      "Open the lead again from Leads. Under People on this lead, click <span class='man-key'>+ Add a person</span>, add the hotel's manager and click <span class='man-key'>Save the people</span>.",
      "After the visit, click <span class='man-key'>+ Log activity</span>, choose Meeting, type a subject and a follow-up date, and click <span class='man-key'>Log</span>. You should see <i>Activity logged</i>.",
      "When they ask for a price, click <span class='man-key'>Create Customer</span>, then <span class='man-key'>Create Quotation</span>. You should see <i>Quotation created (draft)</i> and the quotation open for the new customer."
    ],
    fields: [
      ["Opportunity name", "What the lead is called, at the top of the form.", "required"],
      ["Customer", "An existing customer, or <i>(none yet)</i>. <i>+ Add a new customer...</i> creates one. A lead needs a customer or a contact name, email or phone.", "optional"],
      ["Contact name, Email, Phone", "The person to follow up with, if they are not yet a customer. Phone has a dialling code, an area code and the number.", "optional"],
      ["Expected revenue", "What the deal is worth if won. Used in the pipeline totals.", "optional"],
      ["Probability", "Your chance of winning, 0 to 100. A new lead starts at 10. Used in the weighted forecast.", "optional"],
      ["Source", "Where the lead came from, such as a referral or the website.", "optional"],
      ["Area", "The sales area or round it belongs to. Suggests areas already used.", "optional"],
      ["Map pin", "A maps link to the exact spot. <i>Open the map</i> appears once saved.", "optional"],
      ["How they stand", "Where the prospect is with you, such as Interested or Has another supplier. Suggests values already used.", "optional"],
      ["Their project stage", "How far along the prospect's own project is, which decides when to call.", "optional"],
      ["Next action, Owner of it, By when", "The single next step, who does it and by when.", "optional"],
      ["What we have from them", "What they have given you to quote from, such as drawings or a brief.", "optional"],
      ["Quoted", "The amount you quoted and the day you sent it.", "optional"],
      ["Against what specification", "What the quoted price was built on.", "optional"],
      ["Notes", "The running record of anything else.", "optional"],
      ["Stage bar", "The stages across the top. A new lead starts in the first stage; clicking a stage on a saved lead changes it at once. A stage marked as a won stage marks the lead won: its probability goes to 100% and you see <i>Marked won</i>. Choosing that stage in the list's Stage column does the same.", "auto"],
      ["People on this lead", "On a saved lead: each person's Name, Role, Phone and Email. The first is the primary contact.", "optional"],
      ["Photos &amp; files", "On a saved lead: site photos and documents. Images are compressed automatically.", "optional"],
      ["Log activity: Type, Follow-up date, Subject, Note, Already done", "Type is Call, Email, Meeting, Note or Task. Tick Already done to log it as completed.", "optional"]
    ],
    buttons: [
      ["New", "Opens a blank lead."],
      ["Save", "Saves the lead and returns to the Pipeline."],
      ["Discard", "Returns to the Pipeline without saving."],
      ["Delete", "On a saved lead. Removes it for good after you confirm. Archiving from the list is usually better."],
      ["Create Customer", "Shown when the lead has no customer. Creates a customer from the contact name, or the lead name, with the email and phone, and links it."],
      ["Create Quotation", "Creates a draft quotation for the lead's customer, noted <i>From opportunity</i>, and opens it."],
      ["Create Tender", "Creates a draft tender for the lead's customer, with the lead name, the expected revenue as its value and a 15% margin, linked back to the lead, and opens it."],
      ["Create Event and Open Event", "Creates an event in the Events app from the lead, or opens the one already made."],
      ["+ Add a person, Save the people, Remove", "Add rows for the people on the lead, save them together, or remove one after you confirm."],
      ["+ Log activity and Mark done", "Record a call, email, meeting, note or task, and tick off a follow-up when it is done."],
      ["Select, Archive, Delete (list)", "Tick leads in the list, then Archive them (hidden but kept) or Delete them for good."],
      ["A cell (list)", "Click a cell in Opportunity, Area, Contact, Phone, How they stand, Their stage, Stage, Next action, Owner, By when or Quoted, type, and press Enter to save."]
    ],
    after: "Leads change nothing in your accounts. Create Customer adds a contact. Create Quotation, Create Tender and Create Event make a draft document in Sales, Estimation or Events linked to the lead; those follow their own rules from there.",
    links: [
      { name: "Pipeline", how: "The same active leads as columns by stage, with the forecast.", to: "crm.pipe" },
      { name: "Stages", how: "The stages a lead moves through.", to: "crm.stages" },
      { name: "Customers", how: "Create Customer adds the lead's contact as a customer.", to: "cust" },
      { name: "Quotations", how: "Create Quotation opens a draft quotation there.", to: "so.list" },
      { name: "Tenders", how: "Create Tender opens a draft tender there.", to: "est.list" },
      { name: "Events", how: "Create Event starts an event from the lead.", to: "events.list" }
    ],
    mistakes: [
      ["Name required", "The opportunity name at the top is empty. Type a name."],
      ["Add a customer or a contact name / email / phone so this opportunity can be followed up.", "The lead has no way to reach anyone. Pick a customer or fill in a contact name, email or phone."],
      ["Link or create a customer first (use Create Customer).", "Create Tender needs a customer saved on the lead. Click Create Customer, or pick a customer and Save, then try again."],
      ["Link or create a customer first", "Create Quotation needs a customer saved on the lead. Pick one and Save, or use Create Customer."],
      ["Could not save: (reason)", "The lead or its people could not be saved, often because your role cannot manage the CRM."]
    ],
    tips: [
      "Save after picking a customer: the Create buttons use the customer saved on the lead, not the one just chosen.",
      "Group the list by Area to plan a round of visits, and filter to Has a next action for the week's calls.",
      "The Lost filter shows archived leads and those with a lost reason."
    ]
  },

  "crm.stages": {
    title: "Stages",
    what: "Stages are the steps a lead moves through, and the columns of the Pipeline. This screen lists them with their order and whether one is marked as the won stage. You add stages here, and open one to rename it, move it, change whether it is the won stage, or delete it when no lead is in it. The order number decides where each column sits.",
    when: [
      "Your sales process has a step the default stages do not cover, such as Site visit or Negotiation.",
      "You want to check the order the pipeline columns appear in."
    ],
    how: [
      "Open <b>CRM &rsaquo; Configuration &rsaquo; Stages</b>. For this example, a kitchen fitter adds a Design visit step between Qualified and Proposition.",
      "Read the list. If it is empty, open the Pipeline once: it creates New (10), Qualified (20), Proposition (30) and Won (40).",
      "Click <span class='man-key'>New</span>. The <b>New pipeline stage</b> box opens.",
      "Type <i>Design visit</i> in <b>Name</b> and 25 in <b>Order</b>, and leave <b>Won stage</b> on No.",
      "Click <span class='man-key'>Save</span>. You should see <i>Stage added</i> and the stage in the list.",
      "Open the Pipeline. You should see a Design visit column between Qualified and Proposition.",
      "Later the step is renamed. Back in Stages, click the <i>Design visit</i> row, change the Name to <i>Showroom visit</i> and click <span class='man-key'>Save</span>. You should see <i>Stage saved</i>, and the Pipeline column is renamed."
    ],
    fields: [
      ["Name", "What the stage is called, as the pipeline column and the stage bar show it.", "required"],
      ["Order", "Where the stage sits: lower numbers come first. It starts at 50.", "optional"],
      ["Won stage", "Marks a stage as a won stage. Moving a lead into it, from the stage bar on the lead or the Stage column in Leads, marks the lead won: its probability goes to 100%, and the Pipeline counts it under Won instead of in the open pipeline. Creating the customer, quotation or tender is still done with the buttons on the lead.", "optional"]
    ],
    buttons: [
      ["New", "Opens the New pipeline stage box."],
      ["A row", "Opens that stage to rename it, change its order or won flag, or delete it."],
      ["Save and Cancel", "Save the stage, or close the box without saving."],
      ["Delete", "In an opened stage. Deletes it after you confirm, but only when no lead is in that stage."]
    ],
    after: "A new stage adds a column to the Pipeline and a step to every lead's stage bar; renaming one renames both. Nothing in your accounts changes.",
    links: [
      { name: "Pipeline", how: "Each stage is a column there.", to: "crm.pipe" },
      { name: "Leads", how: "The Stage column and the stage bar use these stages.", to: "crm.leads" }
    ],
    mistakes: [
      ["Name required", "The stage has no name. Type one."],
      ["Could not save: (reason)", "The stage could not be added, often because your role cannot manage the CRM."],
      ["(Stage) is used by (n) lead(s). Move them to another stage first, then delete it.", "Leads are still in that stage. Move them from the stage bar on each lead, or the Stage column in Leads, then delete the stage."]
    ],
    tips: [
      "Leave gaps in the order numbers, such as 10, 20, 30, so a new stage can slot in between."
    ]
  },

  "crm.shared": {
    title: "Shared with me",
    what: "The leads, tenders and clients that <b>a colleague chose to share with you</b>. When your client list is private you see only your own clients, the ones nobody owns, and the ones on this list. A tender shared with someone who has no Estimation access opens as a summary: its stage, the amount offered, the notes and the files, never the costs or the margin.",
    when: [
      "A colleague says they shared a client with you.",
      "You and a colleague are working the same client and you need their notes or files."
    ],
    how: [
      "Open <b>CRM &rsaquo; Shared with me</b>. For this example, Sara shared the tender <i>Harbour offices</i> with you.",
      "Find <i>Harbour offices</i>. You should see <b>Tender</b> under Kind, its stage, the amount offered and <i>Sara</i> under Shared by.",
      "Click it. Without Estimation access you should see the summary with its notes and files; with it, the tender itself opens.",
      "Click <span class='man-key'>+ Log activity</span>, type <i>Client asked for a sample</i> and press <span class='man-key'>Log</span>. Sara sees the note on her tender.",
      "To share one of yours, open the lead, tender or client and pick a name under <b>+ Share with...</b>. You should see the name appear under <b>Shared with</b>, and that person gets a notification."
    ],
    fields: [
      ["Kind", "Lead, Tender or Client.", "auto"],
      ["Stage", "Where it stands in the CRM or bid pipeline.", "auto"],
      ["Client", "The client, or the contact when no client is linked yet.", "auto"],
      ["Offered", "The latest amount quoted.", "auto"],
      ["Shared by and On", "Who shared it, and when.", "auto"]
    ],
    buttons: [
      ["A row", "Opens the lead, the client or the tender."],
      ["+ Log activity", "In a tender's summary. Adds a note or a follow-up its owner sees too."],
      ["Close", "Closes the summary."]
    ],
    after: "Nothing changes for the owner except the notes and files you add. When the owner stops sharing, the record leaves this list and you can no longer open it.",
    links: [
      { name: "Pipeline", how: "Leads shared with you also appear there, marked Shared with you in Leads.", to: "crm.pipe" },
      { name: "Bid pipeline", how: "Tenders shared with you appear there when you have Estimation.", to: "est.pipe" }
    ],
    mistakes: [
      ["Only the owner or a manager can share this.", "It was shared with you, so you cannot pass it on. Ask the owner to share it."],
      ["That person cannot open this company.", "They have no access to this company. Ask whoever manages users."],
      ["Only a manager can change whose client this is. You can share it instead.", "With a private client list you cannot hand a client over. Share it, or ask a manager to change the owner."]
    ],
    tips: [
      "Whether somebody's client list is private is set in Settings, Users &amp; Roles, with the Client list button."
    ]
  },

  "est.pipe": {
    title: "Bid pipeline",
    what: "Every bid as a card, in <b>one column per stage</b>, from being priced to won or lost. It holds the same tenders as the Tenders list. Moving a card changes the tender's stage and the status behind it, so the win rate follows. An offer emailed with its number in the subject moves itself to the first Sent stage.",
    when: [
      "You want to see where every bid stands at a glance.",
      "A client answered and the bid needs to move.",
      "You are deciding which bids to chase this week."
    ],
    how: [
      "Open <b>Estimation &rsaquo; Pipeline</b>. For this example, the client of <i>Warehouse roof, Unit 4</i> asked for time to decide.",
      "Find the card <i>Warehouse roof, Unit 4</i> under <b>Submitted</b>. It shows the number, the client, the amount offered and how many days ago it was sent.",
      "Drag it to <b>To follow up</b>. You should see <i>Moved to To follow up</i>. On a phone, open the card and tap the stage at the top instead.",
      "Click the card, then <span class='man-key'>+ Log activity</span>. Choose <b>Call</b>, set a follow-up date, type <i>Decision expected Monday</i> and press <span class='man-key'>Log</span>.",
      "To let a colleague see this bid, pick their name under <b>+ Share with...</b>. You should see it appear under <b>Shared with</b>.",
      "To add a bid, press <span class='man-key'>+ Add</span> under a column. The new tender starts in that stage."
    ],
    fields: [
      ["Card title", "The tender's name.", "auto"],
      ["Number and client", "Your reference and who it is for.", "auto"],
      ["Amount", "The latest amount offered.", "auto"],
      ["Days", "On a sent bid, days since the last offer went out.", "auto"],
      ["Columns by", "What the columns are. Stage lets you drag; the other groupings are for reading only.", "optional"]
    ],
    buttons: [
      ["New", "Starts a blank tender in the first stage."],
      ["+ Add", "Starts a tender in that column's stage."],
      ["A card", "Opens the tender."],
      ["The view icons", "Switch between the board and the list."]
    ],
    after: "The stage changes on the tender everywhere. Moving a card to a won stage does not create the project: open the tender and press Create project when the contract is agreed.",
    links: [
      { name: "Tenders", how: "The same bids as a list, with costs and margin.", to: "est.list" },
      { name: "Bid stages", how: "Rename, reorder or add the columns.", to: "est.stages" },
      { name: "Shared with me", how: "What colleagues opened to you.", to: "crm.shared" }
    ],
    mistakes: [
      ["Your role cannot move this tender.", "You can read bids but not change them. Ask for Work in Estimation."],
      ["A bid is missing", "It may belong to a colleague with a private client list. Ask them to share it with you."]
    ],
    tips: [
      "Use Filters, then Waiting 30+ days, to see which clients to call first."
    ]
  },

  "est.stages": {
    title: "Bid stages",
    what: "The <b>columns of the bid pipeline</b>. Name them the way your team talks. Each stage also says what it means: being priced, sent, won, lost or cancelled. That meaning is what the win rate and the dashboards count, whatever you call the column.",
    when: [
      "Your bids go through a step that has no column.",
      "A column's name or order does not match how you work."
    ],
    how: [
      "Open <b>Estimation &rsaquo; Configuration &rsaquo; Stages</b>. For this example, you want a column for bids waiting on the director.",
      "Click <span class='man-key'>New</span>, type <i>Waiting for approval</i>, set <b>Order</b> to 15 and leave <b>Means</b> on Being priced.",
      "Click <span class='man-key'>Save</span>. You should see <i>Stage added</i> and the row between your first and second stages.",
      "Open <b>Pipeline</b>. You should see the new column in the same place."
    ],
    fields: [
      ["Name", "The column's name.", "required"],
      ["Order", "Lower numbers come first.", "optional"],
      ["Means", "Being priced, Sent, Won, Lost or Cancelled. Changing it changes the status of every tender in the stage.", "required"]
    ],
    buttons: [
      ["New", "Adds a stage."],
      ["A row", "Opens that stage to change or delete it."],
      ["Save and Cancel", "Save the stage, or close the box without saving."],
      ["Delete", "Deletes a stage that has no tenders in it."]
    ],
    after: "The pipeline and the stage bar on every tender follow at once. When Orbit sets a status itself, such as Mark Lost, the tender goes to the first stage with that meaning.",
    links: [
      { name: "Bid pipeline", how: "Each stage is a column there.", to: "est.pipe" },
      { name: "Tenders", how: "The Stage column uses these names.", to: "est.list" }
    ],
    mistakes: [
      ["Name required", "Type a name for the stage."],
      ["Move the tenders out of this stage first.", "Tenders are still in it. Move them in the pipeline, then delete it."]
    ],
    tips: [
      "Cancelled is separate from Lost, so a job the client dropped does not lower your win rate."
    ]
  },

  "est.templates": {
    title: "Cost sheet templates",
    what: "The <b>ready-made cost sheets</b> a bid can start from. Each one holds your columns, rates, factors and formulas with the lines left empty, for one kind of work and one size of job. A template holds your rates, so only the people who may see costs can open this screen.",
    when: [
      "You price the same kind of work again and again and want every bid built the same way.",
      "A rate changed and the next bids should start from the new one.",
      "You finished a good cost sheet and want to keep its layout."
    ],
    how: [
      "The quickest way is from a bid. Open a tender whose cost sheet you like. For this example it prices sliding windows for a small house.",
      "In the sheet open <b>File</b> and click <span class='man-key'>Save as a template</span>.",
      "Name it <i>Sliding windows, small job</i>, type <i>Sliding windows</i> in <b>What it prices</b> and pick <b>Small</b>.",
      "Leave <b>Empty the typed figures of the lines and keep their formulas</b> ticked, and click <span class='man-key'>Save template</span>. You should see <i>Template saved</i>.",
      "Open <b>Estimation &rsaquo; Configuration &rsaquo; Cost sheet templates</b>. The template is in the list. Open it and check the yellow cells: they are the rates the next bid starts with.",
      "Now use it. On a new tender open the <b>Costing</b> tab of the sheet, click <span class='man-key'>Use a template</span> and, under Sliding windows, click <b>Small</b>. The sheet is replaced by the template and is ready to fill in."
    ],
    fields: [
      ["Template name", "What you call it. It shows in the list and in the message when a bid uses it.", "required"],
      ["What it prices", "The kind of work. Templates with the same words here stand together when a bid picks one.", "optional"],
      ["Size of the job", "Small, Medium, Large, or Any. What each size means is yours to decide: write it in When to use it.", "optional"],
      ["When to use it", "A short line shown under the button, for example <i>Up to 50 m2</i>.", "optional"],
      ["Active", "Untick it to stop offering the template without losing it.", "optional"],
      ["Cost sheet", "The sheet itself, with the same ribbon, formulas and factors as on a tender.", "required"]
    ],
    buttons: [
      ["New", "Starts an empty template. Bring in an Excel file from the Costing tab to fill it."],
      ["Save", "Keeps the template. Ctrl+S in the sheet does the same."],
      ["Duplicate", "Makes a copy, to turn a small-job template into a medium one."],
      ["Discard", "Goes back to the list."],
      ["Delete", "Removes the template after you confirm. Bids made from it stay."]
    ],
    after: "A bid takes a copy. Changing a template changes the next bids only, never the ones already made.",
    links: [
      { name: "Tenders", how: "Use a template and Save as a template are in the cost sheet of a bid.", to: "est.list" },
      { name: "Who sees costs", how: "The same people can open the templates.", to: "est.costs" },
      { name: "Priced items", how: "Rates with their history, for lines built item by item.", to: "est.items" }
    ],
    mistakes: [
      ["Give the template a name", "The name is empty. Type one and save again."],
      ["The templates did not load: (reason)", "The connection dropped or your role cannot read them. Reload and try again."],
      ["A bid still shows the old rate", "It was made before the template changed. Change the rate in that bid's Factors panel."],
      ["The menu does not show this screen", "Costs are kept to named people in this company and you are not one of them."]
    ],
    tips: [
      "Put rates in yellow factor cells, never inside the formulas of a line. A bid can then change them in one place.",
      "Write a rate as <b>$K$5</b> or by its name in the formulas. A plain K5 moves when the row is copied, and the line reads an empty cell."
    ]
  },

  "est.costs": {
    title: "Who sees costs",
    what: "The <b>people who may see what a bid costs you</b> in this company: the cost sheet, the margin, the pricing notes, the costing files and the project cost budget. Until somebody is ticked, everyone whose role opens Estimation or Sales sees them. Once somebody is ticked, only the ticked people do, whatever their role.",
    when: [
      "Costs and profit should stay with the owner and the estimator.",
      "The estimator changed, or somebody new prices your bids."
    ],
    how: [
      "Open <b>Estimation &rsaquo; Configuration &rsaquo; Who sees costs</b>. For this example, only you and Sara should see costs.",
      "Tick your own name. You should see <i>Saved</i>, and the note changes to <b>Limited to the people ticked below</b>.",
      "Tick <i>Sara</i>.",
      "Ask a colleague who is not ticked to open a tender. They should see <b>Priced items</b> with quantities and selling prices, and no cost or margin."
    ],
    fields: [
      ["Person", "Everybody who can open this company.", "auto"],
      ["Sees costs", "Ticked: sees costs, margins, costing files and project cost budgets of this company.", "optional"]
    ],
    buttons: [
      ["Sees costs", "Saves as soon as you tick or untick it."]
    ],
    after: "It applies at once, in lists, exports, prints, files and backups. For people who are not ticked, Job Cost, Project P&L and WIP Schedule leave the menu. Purchase orders and supplier bills stay with the roles that work on them.",
    links: [
      { name: "Tenders", how: "Cost and Margin columns show only for the ticked people.", to: "est.list" },
      { name: "Cost sheet templates", how: "They hold your rates, so they are closed the same way.", to: "est.templates" },
      { name: "Job Cost", how: "Closed to people who are not ticked.", to: "proj.jobcost" }
    ],
    mistakes: [
      ["Only the owner decides who sees estimate costs.", "Your role is not Owner. Ask the owner to change the list."],
      ["That person cannot open this company.", "They have no access to this company. Ask whoever manages users."],
      ["I unticked everybody", "Then nobody is limited and the roles decide again. Tick the names you want."]
    ],
    tips: [
      "Keep the estimator's Excel under <b>Costing files</b> on the tender. The Drawings &amp; files box is open to everyone who sees the bid."
    ]
  },

  "est.items": {
    title: "Priced items",
    what: "The <b>things you price in every bid</b>, each with its unit, its cost and its sale price: a window system per m2, a day of labour, a service. They are products you can sell, but of their own kind, so they never mix with the goods you buy and stock. Every price keeps its date, so you can see how it moved.",
    when: [
      "You price the same work again and again and want one agreed rate.",
      "A supplier or labour rate changed and the next bids must use the new one.",
      "You want to see what an item cost last year and what you sold it for."
    ],
    how: [
      "Open <b>Estimation &rsaquo; Priced items</b> and click <span class='man-key'>New</span>. For this example, a contractor sells painting by the square metre.",
      "Type <i>Interior painting, two coats</i> as the name, <i>PRI-010</i> as <b>Code</b>, <i>Finishes</i> as <b>Category</b>, <i>Labour</i> as <b>Cost part</b>, <i>m2</i> as <b>Unit</b> and <i>area</i> as <b>Measured by</b>.",
      "Under <b>Current price</b> type 4 in <b>Cost</b> and 25 in <b>Markup %</b>. <b>Sale price</b> becomes 5.",
      "Click <span class='man-key'>Save</span>. You should see <i>Saved</i> and one line under <b>Price history</b>, dated today.",
      "Next month change <b>Cost</b> to 4.4 and save. The history now shows both prices, the newest first.",
      "On a quotation, pick the item like any other product: its sale price fills in for people who see costs."
    ],
    fields: [
      ["Item name", "What you sell, as you would write it in an offer.", "required"],
      ["Code", "A short code of your own. Two priced items cannot share one.", "optional"],
      ["Category", "A group such as Systems or Labour. It is kept under <b>Priced items</b>, apart from product categories.", "optional"],
      ["Cost part", "Which part of the cost it is counted under, in the bid and on the project. A list of your cost codes, or free text while you have none.", "optional"],
      ["Unit", "What one price covers: m2, m, pcs, day.", "required"],
      ["Measured by", "How the quantity is taken off: area, perimeter, piece.", "optional"],
      ["Active", "Untick it to stop using the item. Its history stays.", "optional"],
      ["Cost", "What one unit costs you, before tax.", "optional"],
      ["Markup %", "What you add on the cost. Changing it changes the sale price.", "optional"],
      ["Sale price", "What you charge for one unit, before tax. Type it directly and the markup follows.", "optional"],
      ["Small piece and Large piece", "A cost per unit for small and for large pieces, with the area in m2 where each begins, such as under 2 m2 and from 6 m2. A small window costs more per m2 because its corners and handles are shared by less area. The markup of the normal price applies to both. Leave them empty when size makes no difference.", "optional"],
      ["Lowest cost and Highest cost", "The range seen in your bids, to judge a new price against.", "optional"],
      ["To check", "Ticked when the price needs confirming before anyone relies on it. The list has a filter for these.", "optional"],
      ["Note", "Where the price came from.", "optional"],
      ["Used in bids", "The bids that picked this item, with the cost and sale price used in each. A bid keeps its own prices when the item changes.", "auto"],
      ["Bids and Last priced (list)", "How many bids used it and when, if that was loaded with the item.", "auto"]
    ],
    buttons: [
      ["Save", "Stores the item. A changed cost or sale price starts a new line in the history from today."],
      ["Discard", "Leaves without saving."]
    ],
    after: "The item can be picked on quotations and customer invoices. It does not appear in purchase orders, requests for quotation, stock, production or menu lists. In Products it carries a <b>Priced item</b> mark.",
    links: [
      { name: "Who sees costs", how: "Once people are ticked there, only they see the cost and the sale price of these items.", to: "est.costs" },
      { name: "Tenders", how: "From priced items on a bid builds a line out of them.", to: "est.list" },
      { name: "Cost Codes", how: "The list the cost part is chosen from.", to: "cost.codes" },
      { name: "Products", how: "The goods you buy, stock and sell.", to: "products" }
    ],
    mistakes: [
      ["Another priced item already has this code", "Give it another code, or open the item that has it."],
      ["Say what one price covers: pick a unit", "The Unit is empty. Pick or type one."],
      ["Give both the m2 and the cost of a small piece, or leave both empty", "A size needs its limit in m2 and its cost. The same goes for a large piece."],
      ["The cost and sale price are missing", "They are kept to the people chosen under Who sees costs. Ask the owner."],
      ["The price is 0 when I pick the item on a quotation", "You do not see this company's costs, so its rate does not fill in. Type the price agreed for this client."]
    ],
    tips: [
      "Give a price a <b>Note</b> such as the bid or supplier offer it came from. A year later it tells you whether to trust it."
    ]
  },

  "est.compare": {
    title: "Estimate vs real cost",
    what: "Shows for <b>every project</b> what it was estimated to cost, what has been ordered and spent, and where it is heading. Open a project to see it <b>part by part</b>: materials, labour and your other cost codes. It is how you learn whether your rates were right before you price the next job.",
    when: [
      "A project is running and you want to know whether it stays inside its estimate.",
      "A project is finished and you want to see which part was priced too low.",
      "You are about to price a similar job."
    ],
    how: [
      "Open <b>Estimation &rsaquo; Estimate vs real cost</b>. You should see one row per project that has an estimate, a budget or a cost.",
      "Take a kitchen refit estimated at 10,000: joinery 7,000 and labour 3,000. Orders of 7,600 for joinery show in <b>Ordered</b>.",
      "Read the row: Estimate 10,000.00, Ordered 7,600.00, Forecast 10,600.00, Over estimate 600.00 in red.",
      "Click the project. The joinery row shows the 600 over, and the labour row shows <i>Not recorded</i> until labour is logged.",
      "Click the tender under the project's name to see how the line was priced."
    ],
    fields: [
      ["Estimate", "The cost of the tender the project came from. <i>budget</i> beside it means there is no estimate, so the project's cost budget is used.", "auto"],
      ["Ordered", "Purchase orders on the project that are sent, confirmed or done, before tax.", "auto"],
      ["Spent", "Posted bills for services, material issued from the store at cost price, and install labour.", "auto"],
      ["% spent", "Spent as a percentage of the estimate.", "auto"],
      ["Forecast", "Part by part, the larger of the estimate, and what is spent plus still on order.", "auto"],
      ["Over estimate", "Forecast minus estimate. Red when above zero.", "auto"],
      ["Contract value and Forecast margin (project)", "What the client pays, and what is left after the forecast cost.", "auto"]
    ],
    buttons: [
      ["Filters", "<i>With orders or costs</i>, <i>Over estimate</i> and <i>No estimate</i>."],
      ["Tender number (project)", "Opens the bid the estimate comes from."]
    ],
    after: "This screen only reads. Nothing is changed or posted. When a company keeps its costs to named people, only they can open it.",
    links: [
      { name: "Tenders", how: "Where the estimate is made. Mark Won links it to its project.", to: "est.list" },
      { name: "Cost Codes", how: "The parts, and which product types fall under each.", to: "cost.codes" },
      { name: "Purchase Orders", how: "Put the project on the order. Cost parts moves a line to another part.", to: "po.list" },
      { name: "Material Issues", how: "Stock is charged to the project when it leaves the store.", to: "inv.issues" },
      { name: "Who sees costs", how: "The people who can open this screen.", to: "est.costs" }
    ],
    mistakes: [
      ["A project is missing", "It has no estimate, budget, order or cost yet, or its orders do not carry the project."],
      ["Spent is far below Ordered", "Stocked material counts as spent when it is issued to the project, not when its bill arrives. Issue it from the store."],
      ["Amounts in EUR are left out", "There is no exchange rate for that currency. Add one in Accounting, Exchange Rates."],
      ["Costs sit on Uncoded", "Their products have no cost part. Add the product type to a cost code in Cost Codes."]
    ],
    tips: [
      "The forecast never goes below the estimate: a saving is only certain once that part of the job is finished."
    ]
  },

  "est.list": {
    title: "Tenders",
    what: "A <b>tender</b> is a priced bid for a construction job. You build the cost of every item in a <b>cost sheet</b> that works like Excel: a ribbon, a formula bar, factors in yellow cells, several sheets and your own formulas. You can start it from a template or bring in the Excel file you already use, and Orbit reads the total cost, the total value and the margin out of it. Track it from draft to submitted, and when you win, <span class='man-key'>Mark Won</span> creates the project with its contract value, cost budget and schedule of values already filled in. It is also the <b>register of every quotation you send</b>: an offer emailed from your mailbox with its number at the start of the subject (for example <i>AV.3682.26 Tilal views-R2</i>) and a PDF attached becomes a tender on its own, and each send is listed under <b>Revisions sent</b>.",
    when: [
      "A client has invited you to price a job.",
      "You need a cost build-up with a margin, not a simple quotation.",
      "A bid has been submitted, won or lost and its status needs recording.",
      "A won bid needs to become a project.",
      "You want to know which offers went out, at what price, and which are still waiting for an answer."
    ],
    how: [
      "Open <b>Estimation &rsaquo; Tenders</b> and click <span class='man-key'>New</span>. For this example, a contractor prices a warehouse roof replacement.",
      "Type <i>Warehouse roof, Unit 4</i> as the tender name, pick the <b>Client</b>, set <b>Default margin %</b> to 12 and set <b>Valid until</b>.",
      "In the first row of the cost sheet type <i>R1</i> in Code, <i>Strip existing roof</i> in Description, m2 in Unit, 1,500 in Qty and 6.00 in Unit cost. You should see Cost 9,000.00 and Sell 10,080.00.",
      "Type straight into the row under it: <i>R2</i>, <i>Insulated panels, supply and fix</i>, m2, 1,500 and 38.00. The new row takes the formulas of the one above. Cost shows 57,000.00.",
      "Now a <b>factor</b>. Suppose 5% of the panels are cut to waste. Click an empty cell to the right, such as J1, type 5% and press Enter. Select J1 again, open the <b>Costing</b> tab, click <span class='man-key'>New factor</span>, name it <i>Waste</i> and save. The cell turns yellow and Waste shows in the Factors panel.",
      "Click the Unit cost of R2 and type <i>=38*(1+Waste)</i>. It becomes 39.90 and Cost 59,850.00. Change Waste to 3% in the panel and every formula that uses it follows. For the rest of this example, type 38 back.",
      "To break a row down, add rows under it, select them and click <span class='man-key'>Group</span> on the Costing tab. The row above then totals them.",
      "To price a line from your own rates instead, open <b>Insert</b> and click <span class='man-key'>Priced items</span>. Type the code, description, quantity, width and height, then pick each item: its quantity per unit fills in from the size, and its price is copied into the bid. <b>Add line</b> puts the line in the sheet with its cost and margin.",
      "Read the totals under the sheet: Total cost 66,000.00, Total value (sell) 73,920.00, Margin 7,920.00 (10.7%).",
      "Click <span class='man-key'>Save</span>, or press Ctrl+S in the sheet. You should see <i>Saved</i> and a number such as <i>TND/2026/0003</i>. Click <span class='man-key'>Print</span> for the estimate to send.",
      "Once sent, click <span class='man-key'>Mark Submitted</span>, or click a stage in the bar at the top. The stage moves to <b>Submitted</b>.",
      "When the client accepts, click <span class='man-key'>Mark Won</span>. You should see <i>Tender won - project created with cost budget &amp; schedule of values</i> and the new project open.",
      "Do you price in Excel already? On the Costing tab click <span class='man-key'>Bring in Excel</span> and pick the file. Orbit works out every formula again and tells you whether each result is the one Excel had. Check the columns it read as code, quantity, cost and selling price, check the total, then click <b>Use this file</b>. All the sheets of the file come in with their formulas.",
      "For the next bid of the same kind, click <span class='man-key'>Use a template</span> on the Costing tab and pick the kind of work and the size of the job. Fill in the yellow cells and the lines.",
      "Offers sent by email need no typing. Say the bidding team emails <i>AV.3682.26 Tilal views-R2</i> with the PDF attached: once the mailbox is read (Mail &rsaquo; Sent), the list shows a tender <i>AV.3682.26</i>, Rev <i>R2</i>, Last sent and the client's address. Open it, type the total from the PDF (for example 127,747.11 USD) in <b>Offered amount</b> on the R2 row and press Tab. You should see <i>Saved</i>, and the list's <b>Offered</b> column shows USD 127,747.11."
    ],
    fields: [
      ["Tender name", "What the bid is for. It becomes the project name when won. Left blank, it saves as <i>Tender</i>.", "optional"],
      ["Number", "Your tender reference. Left blank, Orbit numbers it TND/ then the year and a sequence. It becomes the project code.", "auto"],
      ["Client", "The customer inviting the tender. Only customers appear. Needed before Mark Won.", "optional"],
      ["Default margin %", "The margin put on new rows of a sheet that has a Margin % column. It starts at 15. Save after changing it: new rows use the value the tender had when it was opened.", "optional"],
      ["Tender date", "When you price or submit the bid. It starts as today.", "auto"],
      ["Valid until", "How long the bid price holds. It prints on the estimate.", "optional"],
      ["Code, Description, Unit (cost sheet)", "The item's code, what it is and its unit.", "optional"],
      ["Qty and Unit cost (cost sheet)", "How many and what one costs you.", "optional"],
      ["Cost part columns (cost sheet)", "A new tender has one unit cost column per cost code when the company has six or fewer, such as Glass / unit. Unit cost adds them up, and the project is later compared part by part.", "optional"],
      ["Items of a line", "Each item's quantity in one unit of the line, its cost and its sale price as used in this bid. Changing a price here changes this bid only. When the price list has moved, today's price is shown and <b>Use today's prices</b> takes it.", "optional"],
      ["Cost (cost sheet)", "Qty times Unit cost, as a formula you can change.", "auto"],
      ["Margin % (cost sheet)", "The row's margin, starting from the default.", "optional"],
      ["Sell (cost sheet)", "Cost plus the margin, as a formula you can change.", "auto"],
      ["Formula bar", "The line over the sheet. It shows the formula of the selected cell with each reference in its own colour, and the same colours frame the cells it reads. Click in it to edit.", "optional"],
      ["Formulas", "Type = to start one, then type or click the cells it uses. Over a hundred functions work as in Excel: SUM, IF, ROUND, SUMIF, SUMPRODUCT, VLOOKUP and more. <b>$A$1</b> stays put when you copy, F4 switches it. <b>Summary!B4</b> reads another sheet. <b>@D</b> means this row's column D.", "optional"],
      ["Factors", "Values the whole sheet uses: waste, an exchange rate, shipping, labour per m2, overheads. They have a yellow cell and a place in the Factors panel. Use the name in a formula, such as <i>=F7*Installation</i>. Change it once and every line follows.", "optional"],
      ["Name box", "Left of the formula bar. It shows the selected cell. Type an address or a factor's name and press Enter to go there.", "optional"],
      ["Cells picked from a list", "Some template columns, such as System, show an arrow beside the cell. Click it, or type part of the name and press Enter.", "optional"],
      ["Sheets", "The tabs at the bottom. The one with a green dot is the sheet the bid reads its lines from. Double-click a tab to rename it.", "optional"],
      ["Dots over the columns", "Green: the bid reads this column as code, quantity, cost or selling price. Orange: it belongs to a cost part. The green bar beside a row number means the row is a line of the bid.", "auto"],
      ["Total cost, Total value (sell), Margin", "The money columns added up over the top-level rows.", "auto"],
      ["Pricing notes and Costing files", "Where the prices came from, and the estimator's own files. Like the costs, only the people allowed to see costs can read them.", "optional"],
      ["Sent to", "The address the offer went to: the first recipient outside your own company. Filled from the email; you can change it.", "auto"],
      ["Lost reason", "Shown once the tender is Lost. Why it was lost: price, timing, no answer, another supplier.", "optional"],
      ["Revisions sent", "One row per offer sent: revision (R0 is the first issue, R2 the second revision), any variant written after it in the subject (such as <i>Discount</i>), the date, the recipients and the PDF names. A revision found in the mailbox has an <b>Email</b> button that opens the message.", "auto"],
      ["Offered amount and currency (revision)", "The total printed on that revision's PDF. Saved as soon as you leave the box. The latest revision that has an amount is the tender's <b>Offered</b> amount in the list.", "optional"],
      ["Whose client", "Who owns this bid. A colleague with a private client list sees it only when it is theirs or shared with them. A manager can change it.", "auto"],
      ["Shared with", "The colleagues the owner opened this bid to.", "optional"],
      ["Notes and follow-ups", "Calls, notes and dates to chase, newest first.", "optional"],
      ["Drawings and files", "Files kept with the bid.", "optional"],
      ["Rev, Last sent, Offered (list)", "The latest revision number, the date it went out and its amount.", "auto"],
      ["Correspondence", "Every email linked to the tender: the offers, and any reply that carries the number in its subject.", "auto"]
    ],
    buttons: [
      ["New", "Starts a blank tender."],
      ["Save", "Saves the tender and its cost sheet. Not shown once a won tender has its project, which locks it."],
      ["Discard", "Goes back to the list."],
      ["Print", "Prints the estimate: code, description, quantity, unit, rate and amount, with the total."],
      ["Delete", "On a saved tender. Removes it for good after you confirm."],
      ["Mark Submitted", "On a draft. Saves and marks it Submitted with today's date."],
      ["Mark Won", "On a draft or submitted tender. Saves, then creates the project and marks the tender Won."],
      ["Create project", "On a tender moved to a won stage that has no project yet. Saves and creates it."],
      ["+ Share with...", "Opens this bid to one colleague. The cross beside a name stops sharing."],
      ["+ Log activity", "Adds a call, a note or a follow-up."],
      ["Mark Lost", "On a draft or submitted tender. Saves and marks it Lost."],
      ["Open project", "On a won tender. Opens the project it created."],
      ["+ Add a revision sent outside the Inbox", "Adds the next revision number dated today, for an offer sent by WhatsApp, by hand or from a mailbox Orbit does not read. Type its amount on the new row."],
      ["Remove (revision)", "Only on a revision added by hand. Deletes that row."],
      ["Email (revision)", "Opens the email the revision was sent in."],
      ["File", "Start from a template, save the sheet as a template, bring in an Excel file, or download the sheet as Excel with its formulas."],
      ["Home tab", "Cut, copy and paste, fonts, fills, borders, alignment, number formats, insert and delete, sum, fill down and find. <b>Factor</b>, <b>Heading</b>, <b>Section</b> and <b>Total</b> are ready-made styles."],
      ["Insert tab", "A line built from priced items, a row, a column, a sheet, a function, a factor or a note on a cell."],
      ["Formulas tab", "Functions with what each one needs, the Factors panel, <b>Show formulas</b> in place of results, and <b>Next error</b>."],
      ["Costing tab", "Priced items on the selected line, Group and Ungroup, new factors, what the bid reads, and the templates."],
      ["Column is...", "On the Costing tab. Says what a column holds for the bid: code, quantity, cost of one, total selling price, or a cost part."],
      ["Clean up", "On the Costing tab. Lists the sheets the price does not read and counts the spare columns, then takes them out. Cost, selling price and lines stay the same: Orbit works them out before and after, and removes nothing if one of them moves. Untick a sheet to keep it. Undo brings everything back."],
      ["Leave out the sheets and columns the price does not use", "In the Bring in Excel window, ticked at first. Old workbooks carry sheets nobody uses any more; this leaves them behind. Untick it to bring in the whole file."],
      ["Lines are the selected rows", "On the Costing tab. Select the rows that are priced lines and click it when a sheet has headings, rates or totals around them. <b>Every row is a line</b> undoes it."],
      ["Full screen", "The corner button of the green bar. Esc brings the form back."],
      ["Right click", "On a cell, a row number or a column letter: insert, delete, hide, size, group, note, make a factor, or pick a column from a list."]
    ],
    after: "A tender posts nothing. Mark Won creates a project named after the tender, with the tender number as its code, the client, and the total sell as its contract value. It adds one cost budget line per cost part, or a single <i>Estimate cost</i> line when the bid is not split, and a schedule of values with one line per priced row that has no rows grouped under it, at its sell amount. The tender is then locked.",
    links: [
      { name: "Projects", how: "Mark Won creates the project there, with its budget and schedule of values.", to: "proj.list" },
      { name: "Customers", how: "The client on the tender becomes the project's customer.", to: "cust" },
      { name: "Leads", how: "Create Tender on a lead starts a tender linked back to it.", to: "crm.leads" },
      { name: "Cost sheet templates", how: "The ready-made sheets a bid can start from.", to: "est.templates" },
      { name: "Priced items", how: "The rates a line can be built from.", to: "est.items" },
      { name: "Estimate vs real cost", how: "Every estimate beside what its project ordered and spent.", to: "est.compare" },
      { name: "Job Cost", how: "The project's cost budget from the tender is compared with actual cost there.", to: "proj.jobcost" },
      { name: "Quotations", how: "For a simple priced offer of products or services, use a quotation.", to: "so.list" }
    ],
    mistakes: [
      ["Set a customer on the tender before marking it Won - the project needs a client to bill against.", "The tender has no Client. Pick one, then click Mark Won again."],
      ["Could not create project: (reason)", "The project could not be created, often because your role cannot create projects. The tender stays open."],
      ["Save failed", "Saving an existing tender did not work, often because your role cannot manage Estimation. Reload and try again."],
      ["Totals show zero", "The sheet no longer knows which column is the cost or the selling price. Select the column, open Costing, click Column is... and pick it. On a sheet with headings, also check that the priced rows are marked with Lines are the selected rows."],
      ["1 priced line has an error and counts as 0", "Shown under the sheet. A formula of that line gives an error such as #REF! or #DIV/0!. Click the message to go to it."],
      ["#NAME?", "The formula uses a function or a factor that does not exist. Check the spelling in the Factors panel."],
      ["These do not: (when bringing in Excel)", "The results listed there are not the ones Excel had. Open the file in Excel and check those cells before you use it."]
    ],
    tips: [
      "Group rows for detail: the row above totals them, and only the rows with nothing under them go to the schedule of values.",
      "Paste works both ways with Excel and Google Sheets.",
      "Drag the small square at the corner of a cell to copy its formula down, or double-click it to fill to the end.",
      "Undo (Ctrl+Z) also brings back the sheet you had before a template or an Excel file.",
      "The Margin column on the list is margin on sell, so 12% on cost shows as 10.7%.",
      "Costs and margins can be kept to named people in Estimation, Configuration, Who sees costs. Everyone else sees Priced items: quantities and selling prices."
    ]
  }

});
