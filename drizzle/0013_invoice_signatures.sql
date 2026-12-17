CREATE TABLE `invoice_signatures` (
	`order_id` text PRIMARY KEY NOT NULL,
	`strokes` text NOT NULL,
	`invoice_version` integer NOT NULL,
	`signed_at` text NOT NULL,
	`recorded_by` text NOT NULL,
	FOREIGN KEY (`order_id`) REFERENCES `orders`(`id`) ON UPDATE no action ON DELETE no action,
	FOREIGN KEY (`recorded_by`) REFERENCES `members`(`id`) ON UPDATE no action ON DELETE no action
);
