import * as React from "react";
import { Slot } from "@radix-ui/react-slot";
import { cva, type VariantProps } from "class-variance-authority";
import { Loader2 } from "lucide-react";

import { cn } from "./utils";

const buttonVariants = cva(
  "inline-flex items-center justify-center gap-2 whitespace-nowrap rounded-lg text-sm font-medium transition-all duration-200 cursor-pointer active:scale-[0.98] disabled:pointer-events-none disabled:opacity-50 disabled:cursor-not-allowed disabled:active:scale-100 [&_svg]:pointer-events-none [&_svg:not([class*='size-'])]:size-4 shrink-0 [&_svg]:shrink-0 outline-none focus-visible:ring-2 focus-visible:ring-[#007BFF]/40 focus-visible:ring-offset-1 aria-invalid:ring-destructive/20 aria-invalid:border-destructive",
  {
    variants: {
      variant: {
        default:
          "bg-[#007BFF] text-white shadow-sm hover:bg-[#0069d9] hover:shadow",
        primary:
          "bg-[#007BFF] text-white shadow-sm hover:bg-[#0069d9] hover:shadow",
        destructive:
          "bg-[#DC3545] text-white shadow-sm hover:bg-[#c82333] hover:shadow focus-visible:ring-[#DC3545]/40",
        outline:
          "border border-[#E5E7EB] bg-white text-[#1A1A1A] hover:bg-[#F5F7FA] hover:border-gray-300",
        secondary:
          "bg-[#F5F7FA] text-[#1A1A1A] border border-[#E5E7EB] hover:bg-gray-100",
        ghost:
          "text-gray-600 hover:bg-gray-100 hover:text-[#1A1A1A]",
        link: "text-[#007BFF] underline-offset-4 hover:underline",
        success:
          "bg-[#28A745] text-white shadow-sm hover:bg-[#218838] hover:shadow",
      },
      size: {
        default: "h-9 px-4 py-2 has-[>svg]:px-3",
        sm: "h-8 rounded-md gap-1.5 px-3 has-[>svg]:px-2.5 text-xs",
        lg: "h-11 rounded-xl px-6 has-[>svg]:px-4",
        icon: "size-9 rounded-lg",
      },
    },
    defaultVariants: {
      variant: "default",
      size: "default",
    },
  },
);

function Button({
  className,
  variant,
  size,
  asChild = false,
  loading = false,
  disabled,
  children,
  ...props
}: React.ComponentProps<"button"> &
  VariantProps<typeof buttonVariants> & {
    asChild?: boolean;
    loading?: boolean;
  }) {
  const Comp = asChild ? Slot : "button";
  const isDisabled = disabled || loading;

  return (
    <Comp
      data-slot="button"
      className={cn(buttonVariants({ variant, size, className }))}
      disabled={isDisabled}
      {...props}
    >
      {asChild ? (
        children
      ) : loading ? (
        <>
          <Loader2 className="size-4 animate-spin" />
          {children}
        </>
      ) : (
        children
      )}
    </Comp>
  );
}

export { Button, buttonVariants };
